# Private data workflow

## Status

The blank CSV template is at `.private/报名敏感资料.csv`. The user will enter identity and personal data on 2026-12-10. This project record contains no personal values. The local `scripts/private-form.ps1` helper has passed synthetic tests and the main-agent review. The independent main-agent run of `private-form-tests` passed. The local tool parsed status for 8 fixed field keys and returned only `present=false`; it returned no personal values to the model.

## Fields

The template has one field per row and columns `field`, `label`, `value`, `used_by`, and `note`. The `used_by` column is blank for all template rows; the helper maps each fixed field key to its reviewed destination. It covers real name, domestic email, phone, national ID, bank account, branch, prior MoonBit participation, and province/city/address as required by the current official form. No passwords, verification codes, or API keys belong in the file.

## Handling rules

- Keep the CSV local and ignored by Git. Do not add it to commits, PRs, logs, screenshots, model context, or external AI endpoints.
- AI agents must never directly read or reveal private values, including with shell readers, search, previews, or screenshots.
- A reviewed local helper may report field presence/status without values. It may copy a user-requested value directly to the clipboard for immediate pasting into the official form, without echoing the value, and must clear the clipboard after use.
- Accessibility inspection must use `emit:false` to discard the raw accessibility tree and return only booleans for whether target fields were filled. No screenshots.
- If the helper cannot ensure values do not enter output, logs, or model context, do not use it. The user fills the official form manually.
- Use conservative judgment. Stop for ambiguity or material risk and do not submit or attest without clear user authorization.
- Never rebind an already-filled registration page through a handle-returning operation such as `cua.getTab` if it exposes the full accessibility tree, and never use screenshots to identify fields or values. Prefer selecting a browser through a content-free handle, then use a silent `tabs.get` operation if the API supports it, followed by `getAXState({emit:false})`; discard the raw tree and emit only fixed field-level `filled` booleans. If the API cannot guarantee both safe binding and value-free inspection, stop automation and have the user fill the page manually. This protects pre-existing identity and bank data as well as newly entered data.

## CSV entry note

Use a plain text editor where practical. If using Excel, import or set the account field as text before entry; Excel may round long account numbers when it interprets them as numeric values.

## Project record

Recorded: 2026-12-09. Data location: `.private/报名敏感资料.csv`. Recorded field names: `full_name`, `email`, `phone`, `national_id`, `bank_account`, `bank_branch`, `moonbit_participation`, and `province_city_address`. Current status: local `Status` parsed all 8 fixed field keys and returned `present=false` for each; it returned no personal values to the model. No personal values are recorded here. Unknown finals arrangements are out of scope for this round and are not a materials blocker.

## Accepted private helper interface

The accepted interface and reviewed invocation forms are:

```powershell
scripts/private-form.ps1 Status
scripts/private-form.ps1 Copy -Field phone -Destination moonbit -TargetUrl 'https://bxup9uklfcb.feishu.cn/share/base/form/shrcnWUMlgpbwHaXgzV7HmNhNhg'
scripts/private-form.ps1 Clear -ExpectedField phone
```

Status returns only fixed field keys and presence booleans. Copy requires `-Field`, `-Destination`, and the exact `-TargetUrl`; targets must pass the HTTPS allowlist. Clear acts only when `-ExpectedField` matches the active copied field. Error text is fixed and must not contain private values. Synthetic tests passed, the main-agent review accepted the tool, and the independent main-agent run of `private-form-tests` passed.

The current Highyou form entry uses HTTP, so automatic Copy to that form is rejected. The user may enter the value manually or use a verified official secure entry URL if one is later confirmed and added through review. Do not relax the HTTPS allowlist for this form.

If browser accessibility is used for post-fill checks, retrieve the accessibility tree with `emit:false` so the raw tree is discarded. Return only booleans indicating whether intended fields were filled. Never capture screenshots.



