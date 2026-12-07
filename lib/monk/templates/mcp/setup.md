## mcp

An agent such as Claude Code calls this app's tools as a signed-in person,
with a Bearer token (a Monk::Auth session) from the "Connect an agent"
page. Tools are in `app/tools/`; the endpoint and the page are commented
examples in `app/routes/mcp.rb`. Nothing to set.

### Check it works

1. `bundle exec rake test` runs `test/mcp_test.rb`, which calls the
   example tool.
2. Uncomment the `mcp-endpoint` and `mcp-connect` blocks in
   `app/routes/mcp.rb`, restart `bin/server`, log in, and open
   `/mcp/connect`: "Get a token" shows the line to paste.
3. By hand, with that token:

   ```bash
   curl -X POST http://localhost:9292/mcp -H "content-type: application/json" \
     -H "Authorization: Bearer TOKEN" \
     -d '{"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "who_am_i"}}'
   ```

   The answer's text is your email. Without the header: 401.
4. Paste the `claude mcp add` line in a terminal and ask Claude Code
   "who am I in {{app}}?".
