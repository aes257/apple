# 2.1.0 (2026-04-24)
- Check if tokens are actually bearer
- Compare state parameter in constant time
- Fix wrong error check

# 2.0.2 (2026-02-23)
- Add more logging regarding requests

# 2.0.1 (2026-02-12)
- Update module path to make Go happy
- Add a super basic README

# 2.0.0 (2026-02-12)
- Move to Codeberg
- Add support for response_mode form_post
- Make HTML text configurable to allow for l10n/i18n (#5)

# 1.1.2 (2025-02-13)
- Add tests for refresh response parsing
- Convert snake_case test names to camelCase
- Fix setupListener wrong error wrapping

# 1.1.1 (2024-08-30)
- Parse and output error_description in errors returned when refreshing the tokens

# 1.1.0 (2024-07-08)
- Add support for setting user agent for requests made by this library
