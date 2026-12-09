# Build the Highyou OPC plan from the allowlisted Markdown and four figures.
# Word export is scripts/export-highyou-bp.ps1. No .private scan.
from __future__ import annotations

import argparse
import hashlib
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_LINE_SPACING
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Mm, Pt, RGBColor, Twips

ROOT = Path(__file__).resolve().parents[1]
MD_PATH = ROOT / "docs" / "submissions" / "highyou-opc.md"
ASSET_DIR = ROOT / "docs" / "submissions" / "assets"
OUT_DIR = ROOT / "docs" / "submissions" / "final"
DOCX_PATH = OUT_DIR / "澄契_高邮OPC商业计划书.docx"
PDF_PATH = OUT_DIR / "澄契_高邮OPC商业计划书.pdf"
WORK_DIR = ROOT / ".work" / "paperwork" / "highyou-bp"
WORD_DOCX = WORK_DIR / "chengqi-highyou-plan.docx"
WORD_PDF = WORK_DIR / "chengqi-highyou-plan.pdf"
EXPORT_PS1 = Path(__file__).resolve().parent / "export-highyou-bp.ps1"
REQUIRED_IMAGES = (
    "ai-draft.png",
    "workbench-diff.png",
    "customer-export.png",
    "architecture.png",
)
FORBIDDEN = (
    "主代理",
    "Neon",
    "Grok",
    "Luna",
    "审阅稿",
    "尚未报名",
    "待本人补充",
    "ad hoc",
    "fd57c70",
    "5443a3e",
    "127.0.0.1",
    "MoonBit 个人申报",
)
INK = "0F2937"
TEAL = "0D7A6F"
MIST = "F2F7F6"
BODY = "1F2937"
MUTED = "5A6577"
LINE = "DDE5E8"
EAST = "微软雅黑"
LATIN = "Microsoft YaHei"
PROJECT = "澄契 ChengQi"


def fail(code: int, message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(code)


def assert_allowlisted(path: Path, root: Path) -> Path:
    resolved = path.resolve()
    if ".private" in resolved.parts:
        fail(3, "refusing a .private path")
    if root.resolve() not in resolved.parents and resolved != root.resolve():
        fail(3, f"path is outside the allowlist: {resolved}")
    return resolved


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    digest.update(path.read_bytes())
    return digest.hexdigest()


def set_run_font(run, size: float, bold=False, color=BODY, italic=False) -> None:
    run.bold = bold
    run.italic = italic
    run.font.size = Pt(size)
    run.font.name = LATIN
    run.font.color.rgb = RGBColor.from_string(color)
    r_pr = run._element.get_or_add_rPr()
    fonts = r_pr.find(qn("w:rFonts"))
    if fonts is None:
        fonts = OxmlElement("w:rFonts")
        r_pr.append(fonts)
    for attr in ("w:ascii", "w:hAnsi", "w:cs"):
        fonts.set(qn(attr), LATIN)
    fonts.set(qn("w:eastAsia"), EAST)
    for attr in ("w:asciiTheme", "w:hAnsiTheme", "w:eastAsiaTheme", "w:cstheme"):
        if qn(attr) in fonts.attrib:
            del fonts.attrib[qn(attr)]


def style_font(style, size: float, bold=False, color=BODY) -> None:
    style.font.size = Pt(size)
    style.font.bold = bold
    style.font.name = LATIN
    style.font.color.rgb = RGBColor.from_string(color)
    style.font.italic = False
    r_pr = style.element.get_or_add_rPr()
    fonts = r_pr.find(qn("w:rFonts"))
    if fonts is None:
        fonts = OxmlElement("w:rFonts")
        r_pr.append(fonts)
    for attr in ("w:ascii", "w:hAnsi", "w:cs"):
        fonts.set(qn(attr), LATIN)
    fonts.set(qn("w:eastAsia"), EAST)
    for attr in ("w:asciiTheme", "w:hAnsiTheme", "w:eastAsiaTheme", "w:cstheme"):
        if qn(attr) in fonts.attrib:
            del fonts.attrib[qn(attr)]


def set_paragraph_spacing(paragraph, before=0, after=4, line=16, keep_next=False, align=None, exact=True) -> None:
    fmt = paragraph.paragraph_format
    fmt.space_before = Pt(before)
    fmt.space_after = Pt(after)
    fmt.line_spacing_rule = WD_LINE_SPACING.EXACTLY if exact else WD_LINE_SPACING.SINGLE
    if exact:
        fmt.line_spacing = Pt(line)
    fmt.keep_together = True
    fmt.keep_with_next = keep_next
    fmt.widow_control = True
    if align is not None:
        paragraph.alignment = align
    p_pr = paragraph._p.get_or_add_pPr()
    snap = p_pr.find(qn("w:snapToGrid"))
    if snap is None:
        snap = OxmlElement("w:snapToGrid")
        p_pr.append(snap)
    snap.set(qn("w:val"), "0")


def shade_cell(cell, fill: str) -> None:
    tc_pr = cell._tc.get_or_add_tcPr()
    for old in tc_pr.findall(qn("w:shd")):
        tc_pr.remove(old)
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), fill)
    tc_pr.append(shd)


def set_cell_border(cell, val="single") -> None:
    tc_pr = cell._tc.get_or_add_tcPr()
    borders = tc_pr.find(qn("w:tcBorders"))
    if borders is None:
        borders = OxmlElement("w:tcBorders")
        tc_pr.append(borders)
    for edge in ("top", "left", "bottom", "right"):
        node = borders.find(qn(f"w:{edge}"))
        if node is None:
            node = OxmlElement(f"w:{edge}")
            borders.append(node)
        node.set(qn("w:val"), val)
        node.set(qn("w:sz"), "4")
        node.set(qn("w:space"), "0")
        node.set(qn("w:color"), LINE)


def set_cell_margins(cell) -> None:
    tc_pr = cell._tc.get_or_add_tcPr()
    mar = tc_pr.find(qn("w:tcMar"))
    if mar is None:
        mar = OxmlElement("w:tcMar")
        tc_pr.append(mar)
    for edge, value in (("top", "60"), ("left", "80"), ("bottom", "60"), ("right", "80")):
        node = mar.find(qn(f"w:{edge}"))
        if node is None:
            node = OxmlElement(f"w:{edge}")
            mar.append(node)
        node.set(qn("w:w"), value)
        node.set(qn("w:type"), "dxa")


def valign_center(cell) -> None:
    tc_pr = cell._tc.get_or_add_tcPr()
    v_align = tc_pr.find(qn("w:vAlign"))
    if v_align is None:
        v_align = OxmlElement("w:vAlign")
        tc_pr.append(v_align)
    v_align.set(qn("w:val"), "center")


def prevent_row_split(row, header=False) -> None:
    tr_pr = row._tr.get_or_add_trPr()
    if tr_pr.find(qn("w:cantSplit")) is None:
        tr_pr.append(OxmlElement("w:cantSplit"))
    if header and tr_pr.find(qn("w:tblHeader")) is None:
        tr_pr.append(OxmlElement("w:tblHeader"))


def add_field(paragraph, instruction: str) -> None:
    begin = paragraph.add_run()
    fld_begin = OxmlElement("w:fldChar")
    fld_begin.set(qn("w:fldCharType"), "begin")
    begin._r.append(fld_begin)
    set_run_font(begin, 8.5, color=MUTED)
    instr = paragraph.add_run()
    instr_text = OxmlElement("w:instrText")
    instr_text.set(qn("xml:space"), "preserve")
    instr_text.text = instruction
    instr._r.append(instr_text)
    set_run_font(instr, 8.5, color=MUTED)
    separate = paragraph.add_run()
    fld_sep = OxmlElement("w:fldChar")
    fld_sep.set(qn("w:fldCharType"), "separate")
    separate._r.append(fld_sep)
    shown = paragraph.add_run("1")
    set_run_font(shown, 8.5, color=MUTED)
    end = paragraph.add_run()
    fld_end = OxmlElement("w:fldChar")
    fld_end.set(qn("w:fldCharType"), "end")
    end._r.append(fld_end)


def add_hyperlink(paragraph, text: str, url: str, size=10.5) -> None:
    part = paragraph.part
    rel_id = part.relate_to(
        url,
        "http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink",
        is_external=True,
    )
    hyperlink = OxmlElement("w:hyperlink")
    hyperlink.set(qn("r:id"), rel_id)
    run = OxmlElement("w:r")
    r_pr = OxmlElement("w:rPr")
    fonts = OxmlElement("w:rFonts")
    fonts.set(qn("w:ascii"), LATIN)
    fonts.set(qn("w:hAnsi"), LATIN)
    fonts.set(qn("w:cs"), LATIN)
    fonts.set(qn("w:eastAsia"), EAST)
    r_pr.append(fonts)
    color = OxmlElement("w:color")
    color.set(qn("w:val"), TEAL)
    r_pr.append(color)
    sz = OxmlElement("w:sz")
    sz.set(qn("w:val"), str(int(size * 2)))
    r_pr.append(sz)
    sz_cs = OxmlElement("w:szCs")
    sz_cs.set(qn("w:val"), str(int(size * 2)))
    r_pr.append(sz_cs)
    underline = OxmlElement("w:u")
    underline.set(qn("w:val"), "single")
    r_pr.append(underline)
    run.append(r_pr)
    text_node = OxmlElement("w:t")
    text_node.set(qn("xml:space"), "preserve")
    text_node.text = text
    run.append(text_node)
    hyperlink.append(run)
    paragraph._p.append(hyperlink)


TOKEN = re.compile("(\\*\\*[^*]+\\*\\*|`[^`]+`|\\[[^\\]]+\\]\\([^)]+\\)|https?://[A-Za-z0-9._~:/?#\\[\\]@!$&'*+,;=%-]*[A-Za-z0-9/#])")


def add_inline(paragraph, text: str, size=10.5, color=BODY, bold=False, italic=False) -> None:
    for part in TOKEN.split(text):
        if not part:
            continue
        if part.startswith("**") and part.endswith("**"):
            run = paragraph.add_run(part[2:-2])
            set_run_font(run, size, bold=True, color=color, italic=italic)
        elif part.startswith("`") and part.endswith("`"):
            run = paragraph.add_run(part[1:-1])
            set_run_font(run, size, bold=bold, color=INK, italic=False)
        elif part.startswith("["):
            match = re.fullmatch(r"\[([^\]]+)\]\(([^)]+)\)", part)
            if match:
                add_hyperlink(paragraph, match.group(1), match.group(2), size)
            else:
                run = paragraph.add_run(part)
                set_run_font(run, size, bold=bold, color=color, italic=italic)
        elif part.startswith("http://") or part.startswith("https://"):
            add_hyperlink(paragraph, part, part, size)
        else:
            run = paragraph.add_run(part)
            set_run_font(run, size, bold=bold, color=color, italic=italic)


def configure_styles(doc: Document) -> None:
    normal = doc.styles["Normal"]
    style_font(normal, 10.5, color=BODY)
    normal.paragraph_format.space_before = Pt(0)
    normal.paragraph_format.space_after = Pt(5)
    normal.paragraph_format.line_spacing_rule = WD_LINE_SPACING.EXACTLY
    normal.paragraph_format.line_spacing = Pt(16)
    section_style = doc.styles["Heading 1"]
    style_font(section_style, 16, bold=True, color=INK)
    section_style.paragraph_format.space_before = Pt(14)
    section_style.paragraph_format.line_spacing_rule = WD_LINE_SPACING.EXACTLY
    section_style.paragraph_format.line_spacing = Pt(22)
    section_style.paragraph_format.keep_with_next = True
    section_style.paragraph_format.keep_together = True
    sub_style = doc.styles["Heading 2"]
    style_font(sub_style, 12, bold=True, color=TEAL)
    sub_style.paragraph_format.line_spacing_rule = WD_LINE_SPACING.EXACTLY
    sub_style.paragraph_format.line_spacing = Pt(18)
    sub_style.paragraph_format.space_after = Pt(4)
    sub_style.paragraph_format.keep_with_next = True
    title = doc.styles["Title"]
    title.paragraph_format.line_spacing_rule = WD_LINE_SPACING.EXACTLY
    title.paragraph_format.line_spacing = Pt(36)
    title.paragraph_format.space_before = Pt(0)
    title.paragraph_format.space_after = Pt(4)
    for border in title.element.xpath("./w:pPr/w:pBdr/w:bottom"):
        border.set(qn("w:val"), "nil")


def configure_section(doc: Document) -> None:
    section = doc.sections[0]
    section.page_width = Mm(210)
    section.page_height = Mm(297)
    section.top_margin = Mm(22)
    section.bottom_margin = Mm(22)
    section.left_margin = Mm(20)
    section.right_margin = Mm(20)
    section.header_distance = Mm(8)
    section.footer_distance = Mm(8)
    grid = section._sectPr.find(qn("w:docGrid"))
    if grid is None:
        grid = OxmlElement("w:docGrid")
        section._sectPr.append(grid)
    grid.set(qn("w:type"), "lines")
    grid.set(qn("w:linePitch"), "320")
    header = section.header.paragraphs[0]
    section.different_first_page_header_footer = True
    header.alignment = WD_ALIGN_PARAGRAPH.LEFT
    set_paragraph_spacing(header, 0, 2, 12)
    run = header.add_run("澄契 ChengQi｜人工智能OPC创新创业大赛商业计划书")
    set_run_font(run, 8.5, color=MUTED)
    p_pr = header._p.get_or_add_pPr()
    borders = OxmlElement("w:pBdr")
    bottom = OxmlElement("w:bottom")
    bottom.set(qn("w:val"), "single")
    bottom.set(qn("w:sz"), "6")
    bottom.set(qn("w:space"), "1")
    bottom.set(qn("w:color"), LINE)
    borders.append(bottom)
    p_pr.append(borders)
    footer = section.footer.paragraphs[0]
    footer.alignment = WD_ALIGN_PARAGRAPH.CENTER
    set_paragraph_spacing(footer, 0, 0, 12)
    prefix = footer.add_run("第 ")
    set_run_font(prefix, 8.5, color=MUTED)
    add_field(footer, " PAGE ")
    middle = footer.add_run(" 页 / 共 ")
    set_run_font(middle, 8.5, color=MUTED)
    add_field(footer, " NUMPAGES ")
    suffix = footer.add_run(" 页")
    set_run_font(suffix, 8.5, color=MUTED)
    section.first_page_header.paragraphs[0].text = ""
    section.first_page_footer.paragraphs[0].text = ""
    settings = doc.settings.element
    if settings.find(qn("w:updateFields")) is None:
        update = OxmlElement("w:updateFields")
        update.set(qn("w:val"), "true")
        settings.append(update)


def quote_paragraph(doc: Document, text: str) -> None:
    paragraph = doc.add_paragraph()
    set_paragraph_spacing(paragraph, 2, 6, 16)
    paragraph.paragraph_format.left_indent = Mm(3)
    paragraph.paragraph_format.right_indent = Mm(1)
    p_pr = paragraph._p.get_or_add_pPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:fill"), MIST)
    p_pr.append(shd)
    borders = OxmlElement("w:pBdr")
    left = OxmlElement("w:left")
    left.set(qn("w:val"), "single")
    left.set(qn("w:sz"), "12")
    left.set(qn("w:space"), "8")
    left.set(qn("w:color"), TEAL)
    borders.append(left)
    p_pr.append(borders)
    add_inline(paragraph, text, size=10.5, color=INK)


def add_picture(doc: Document, path: Path, alt: str) -> None:
    from PIL import Image

    with Image.open(path) as image:
        width_px, height_px = image.size
    if path.name == "customer-export.png":
        width, max_height = 110.0, 180.0
    else:
        width, max_height = 168.0, 110.0
    height = width * height_px / width_px
    if height > max_height:
        height = max_height
        width = height * width_px / height_px
    paragraph = doc.add_paragraph()
    paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
    set_paragraph_spacing(paragraph, 4, 1, 12, keep_next=True, exact=False)
    run = paragraph.add_run()
    run.add_picture(str(path), width=Mm(width), height=Mm(height))
    inline = run._element.xpath(".//wp:docPr")
    if inline:
        inline[0].set("descr", alt)
        inline[0].set("title", alt)


def set_table_fixed_width(table, widths: list[int]) -> None:
    tbl = table._tbl
    tbl_pr = tbl.tblPr
    tbl_w = tbl_pr.find(qn("w:tblW"))
    if tbl_w is None:
        tbl_w = OxmlElement("w:tblW")
        tbl_pr.append(tbl_w)
    tbl_w.set(qn("w:w"), str(sum(widths)))
    tbl_w.set(qn("w:type"), "dxa")
    layout = tbl_pr.find(qn("w:tblLayout"))
    if layout is None:
        layout = OxmlElement("w:tblLayout")
        tbl_pr.append(layout)
    layout.set(qn("w:type"), "fixed")
    grid = tbl.find(qn("w:tblGrid"))
    if grid is not None:
        for child, width in zip(list(grid), widths):
            child.set(qn("w:w"), str(width))


def add_table(doc: Document, rows: list[list[str]]) -> None:
    shell = doc.add_table(rows=1, cols=1)
    shell.alignment = WD_TABLE_ALIGNMENT.CENTER
    shell.autofit = False
    usable = 9640
    set_table_fixed_width(shell, [usable])
    prevent_row_split(shell.rows[0])
    host = shell.cell(0, 0)
    set_cell_border(host, val="nil")
    set_cell_margins(host)
    anchor = host.paragraphs[0]
    set_paragraph_spacing(anchor, 0, 0, 2)
    table = host.add_table(rows=len(rows), cols=len(rows[0]))
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    table.autofit = False
    weights = [max(8, len(re.sub(r"\s+", "", cell))) for cell in rows[0]]
    total = sum(weights) or 1
    widths = [max(1100, int(usable * weight / total)) for weight in weights]
    widths[-1] += usable - sum(widths)
    set_table_fixed_width(table, widths)
    for r_index, row_text in enumerate(rows):
        row = table.rows[r_index]
        prevent_row_split(row, header=r_index == 0)
        for c_index, cell_text in enumerate(row_text):
            cell = row.cells[c_index]
            cell.width = Twips(widths[c_index])
            set_cell_border(cell)
            set_cell_margins(cell)
            valign_center(cell)
            if r_index == 0:
                shade_cell(cell, INK)
                color, bold = "FFFFFF", True
            else:
                shade_cell(cell, "FFFFFF" if r_index % 2 else MIST)
                color, bold = BODY, False
            paragraph = cell.paragraphs[0]
            paragraph.clear()
            set_paragraph_spacing(paragraph, 0, 0, 13, keep_next=r_index < len(rows) - 1)
            add_inline(paragraph, cell_text.strip(), size=9, color=color, bold=bold)
    spacer = doc.add_paragraph()
    set_paragraph_spacing(spacer, 0, 2, 4)


def parse_blocks(text: str) -> list[tuple]:
    lines = text.replace("\r\n", "\n").split("\n")
    blocks = []
    index = 0
    seen_h2 = 0
    while index < len(lines):
        line = lines[index].rstrip()
        if not line.strip():
            index += 1
            continue
        if line.startswith("# "):
            blocks.append(("title", line[2:].strip()))
            index += 1
            continue
        if line.startswith("## "):
            seen_h2 += 1
            kind = "subtitle" if seen_h2 == 1 else "h1"
            blocks.append((kind, line[3:].strip()))
            index += 1
            continue
        if line.startswith("### "):
            blocks.append(("h2", line[4:].strip()))
            index += 1
            continue
        if line.startswith("> "):
            blocks.append(("quote", line[2:].strip()))
            index += 1
            continue
        if line.startswith("!["):
            match = re.fullmatch(r"!\[([^\]]*)\]\(([^)]+)\)", line.strip())
            if not match:
                fail(3, f"unreadable image line: {line}")
            blocks.append(("image", match.group(1), match.group(2)))
            index += 1
            continue
        if line.startswith("|"):
            rows = []
            while index < len(lines) and lines[index].strip().startswith("|"):
                raw = lines[index].strip().strip("|")
                cells = [cell.strip() for cell in raw.split("|")]
                if not re.fullmatch(r":?-{3,}:?", cells[0].replace(" ", "")):
                    rows.append(cells)
                index += 1
            blocks.append(("table", rows))
            continue
        if line.startswith("- "):
            items = []
            while index < len(lines) and lines[index].startswith("- "):
                items.append(lines[index][2:].strip())
                index += 1
            blocks.append(("list", items))
            continue
        if line.startswith("*") and line.endswith("*") and not line.startswith("**"):
            blocks.append(("caption", line.strip("*").strip()))
            index += 1
            continue
        paragraph = [line.strip()]
        index += 1
        while index < len(lines) and lines[index].strip() and not lines[index].startswith(("#", ">", "|", "-", "!", "*")):
            paragraph.append(lines[index].strip())
            index += 1
        blocks.append(("p", "".join(paragraph)))
    return blocks


def required_figures() -> dict[str, Path]:
    found = {}
    missing = []
    for name in REQUIRED_IMAGES:
        path = assert_allowlisted(ASSET_DIR / name, ASSET_DIR)
        if not path.is_file():
            missing.append(name)
        else:
            found[name] = path
    if missing:
        fail(2, "missing figures: " + ", ".join(missing))
    return found


def build_document(text: str, figures: dict[str, Path]) -> Document:
    for word in FORBIDDEN:
        if word in text:
            fail(3, f"source contains a forbidden marker: {word}")
    doc = Document()
    configure_styles(doc)
    configure_section(doc)
    for block in parse_blocks(text):
        kind = block[0]
        if kind == "title":
            paragraph = doc.add_paragraph(style="Title")
            set_paragraph_spacing(paragraph, 0, 2, 36, keep_next=True)
            run = paragraph.add_run(block[1])
            set_run_font(run, 28, bold=True, color=INK)
            p_pr = paragraph._p.get_or_add_pPr()
            borders = OxmlElement("w:pBdr")
            bottom = OxmlElement("w:bottom")
            bottom.set(qn("w:val"), "single")
            bottom.set(qn("w:sz"), "16")
            bottom.set(qn("w:space"), "1")
            bottom.set(qn("w:color"), TEAL)
            borders.append(bottom)
            p_pr.append(borders)
        elif kind == "subtitle":
            paragraph = doc.add_paragraph()
            set_paragraph_spacing(paragraph, 6, 4, 20, keep_next=True)
            add_inline(paragraph, block[1], size=14, color=TEAL)
        elif kind == "h1":
            paragraph = doc.add_paragraph(style="Heading 1")
            set_paragraph_spacing(paragraph, 12, 4, 22, keep_next=True)
            run = paragraph.add_run(block[1])
            set_run_font(run, 16, bold=True, color=INK)
        elif kind == "h2":
            paragraph = doc.add_paragraph(style="Heading 2")
            set_paragraph_spacing(paragraph, 8, 3, 18, keep_next=True)
            run = paragraph.add_run(block[1])
            set_run_font(run, 12, bold=True, color=TEAL)
        elif kind == "quote":
            quote_paragraph(doc, block[1])
        elif kind == "image":
            alt, rel = block[1], block[2].replace("\\", "/")
            name = Path(rel).name
            if name not in figures:
                fail(3, f"image is not allowlisted: {rel}")
            add_picture(doc, figures[name], alt)
        elif kind == "caption":
            paragraph = doc.add_paragraph()
            paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
            set_paragraph_spacing(paragraph, 0, 6, 13)
            add_inline(paragraph, block[1], size=9, color=MUTED, italic=True)
        elif kind == "table":
            add_table(doc, block[1])
        elif kind == "list":
            for item in block[1]:
                paragraph = doc.add_paragraph(style="List Bullet")
                paragraph.clear()
                set_paragraph_spacing(paragraph, 0, 1, 16)
                add_inline(paragraph, item, size=10.5)
        elif kind == "p":
            paragraph = doc.add_paragraph()
            set_paragraph_spacing(paragraph, 0, 3, 16)
            whole_bold = block[1].startswith("**") and block[1].endswith("**") and block[1].count("**") == 2
            add_inline(paragraph, block[1], size=10.5, bold=whole_bold)
        else:
            fail(3, f"unknown block {kind}")
    core = doc.core_properties
    core.author = PROJECT
    core.last_modified_by = PROJECT
    core.title = "澄契 ChengQi 商业计划书"
    core.subject = "人工智能OPC创新创业大赛赛道一商业计划书"
    core.category = ""
    core.keywords = ""
    core.comments = ""
    return doc


def scrub_docx(path: Path) -> None:
    core_ns = {
        "cp": "http://schemas.openxmlformats.org/package/2006/metadata/core-properties",
        "dc": "http://purl.org/dc/elements/1.1/",
        "dcterms": "http://purl.org/dc/terms/",
        "xsi": "http://www.w3.org/2001/XMLSchema-instance",
    }
    app_ns = {
        "ep": "http://schemas.openxmlformats.org/officeDocument/2006/extended-properties",
        "vt": "http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes",
    }
    for prefix, uri in {**core_ns, **app_ns}.items():
        ET.register_namespace(prefix if prefix != "ep" else "", uri)
    updated = {}
    with zipfile.ZipFile(path, "r") as source:
        for info in source.infolist():
            payload = source.read(info.filename)
            if info.filename == "docProps/core.xml":
                root = ET.fromstring(payload)
                creator = root.find("dc:creator", core_ns)
                if creator is not None:
                    creator.text = PROJECT
                modified = root.find("cp:lastModifiedBy", core_ns)
                if modified is not None:
                    modified.text = PROJECT
                revision = root.find("cp:revision", core_ns)
                if revision is not None:
                    revision.text = "1"
                payload = ET.tostring(root, encoding="utf-8", xml_declaration=True)
            elif info.filename == "docProps/app.xml":
                root = ET.fromstring(payload)
                for tag in ("Company", "Manager"):
                    node = root.find(f"ep:{tag}", app_ns)
                    if node is not None:
                        node.text = ""
                payload = ET.tostring(root, encoding="utf-8", xml_declaration=True)
            updated[info] = payload
    temp = path.with_suffix(".tmp.docx")
    with zipfile.ZipFile(temp, "w") as target:
        for info, payload in updated.items():
            target.writestr(info, payload)
    temp.replace(path)


def find_pdftoppm() -> str:
    found = shutil.which("pdftoppm")
    if not found:
        fail(4, "pdftoppm was not found on PATH")
    return found


def assert_named_output(path: Path, directory: Path, name: str) -> Path:
    resolved = path.resolve()
    allowed = (directory / name).resolve()
    if resolved != allowed or ".private" in resolved.parts:
        fail(3, f"refusing a path outside its allowlist: {resolved}")
    return resolved


def export_pdf(docx: Path, pdf: Path) -> None:
    docx = assert_named_output(docx, OUT_DIR, DOCX_PATH.name)
    pdf = assert_named_output(pdf, OUT_DIR, PDF_PATH.name)
    if not EXPORT_PS1.is_file():
        fail(4, f"missing Word export script: {EXPORT_PS1}")
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    word_docx = assert_named_output(WORD_DOCX, WORK_DIR, WORD_DOCX.name)
    word_pdf = assert_named_output(WORD_PDF, WORK_DIR, WORD_PDF.name)
    if word_pdf.exists():
        word_pdf.unlink()
    shutil.copyfile(docx, word_docx)
    completed = subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(EXPORT_PS1),
            "-DocxPath",
            str(word_docx),
            "-PdfPath",
            str(word_pdf),
        ],
        check=False,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if completed.returncode != 0:
        fail(4, f"Word export failed with exit {completed.returncode}")
    if not word_pdf.is_file() or word_pdf.stat().st_size < 1000:
        fail(4, "Word did not write a PDF")
    shutil.copyfile(word_docx, docx)
    shutil.copyfile(word_pdf, pdf)


def render_pages(pdf: Path) -> list[Path]:
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    for old in WORK_DIR.glob("page-*.png"):
        old.unlink()
    prefix = WORK_DIR / "page"
    completed = subprocess.run(
        [find_pdftoppm(), "-png", "-r", "120", str(pdf), str(prefix)],
        check=False,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if completed.returncode != 0:
        fail(4, f"pdftoppm failed with exit {completed.returncode}")
    pages = sorted(WORK_DIR.glob("page-*.png"))
    if not pages:
        fail(4, "pdftoppm produced no pages")
    return pages


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--docx-only", action="store_true")
    args = parser.parse_args()
    md = assert_allowlisted(MD_PATH, ROOT / "docs" / "submissions")
    if not md.is_file():
        fail(3, "allowlisted Markdown is missing")
    text = md.read_text(encoding="utf-8")
    blocks = parse_blocks(text)
    print(f"source_sha256={sha256(md)}")
    print(f"blocks={len(blocks)} chars={len(text)}")
    if args.check:
        counts = {}
        for block in blocks:
            counts[block[0]] = counts.get(block[0], 0) + 1
        print(" ".join(f"{key}={value}" for key, value in sorted(counts.items())))
        return
    figures = required_figures()
    doc = build_document(text, figures)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    doc.save(DOCX_PATH)
    scrub_docx(DOCX_PATH)
    print(f"docx={DOCX_PATH}")
    print(f"docx_sha256={sha256(DOCX_PATH)}")
    if args.docx_only:
        return
    export_pdf(DOCX_PATH, PDF_PATH)
    scrub_docx(DOCX_PATH)
    pages = render_pages(PDF_PATH)
    print(f"pdf={PDF_PATH}")
    print(f"pdf_sha256={sha256(PDF_PATH)}")
    print(f"pages={len(pages)}")
    for page in pages:
        print(f"render={page}")


if __name__ == "__main__":
    main()
