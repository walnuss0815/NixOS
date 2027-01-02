# Check: HTTP API

The user is a developer with the reference and `curl`. Go through your use cases as requests, then check these points.

- From nothing to the first successful call: count steps, pages and values to look up. Where does the token come from?
- Every example in the reference runs as written and returns what it shows.
- Names, date formats, IDs and paging are the same across endpoints, and match the words in the UI.
- Provoke missing field, wrong type, unknown ID, no token, missing right and duplicate. Status code fits, and the body names the field and the fix. 200 with an error inside, or 500 for wrong input, is a finding.
- All wrong fields are reported at once, not one per request.
- A use case needs few calls. Many calls for one everyday task mean that an endpoint or filter is missing.
- Repeating a create after a timeout doesn't silently create two, or the reference says how to avoid it.
- Limits, paging and deprecated parts are visible in responses, not only in the docs.
