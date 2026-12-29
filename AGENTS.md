# Ders Hood publishing workflow

- S has authorized publishing every future requested change to `sk21st/ders-hood`, branch `main`.
- Work locally first. Verify syntax and relevant behavior tests before publishing.
- Keep the readable `DersHood.lua` on S's PC. Generate the public build with a
  free online obfuscator and save it as `release/DersHood.lua` locally. Publish
  that artifact as the repository-root `DersHood.lua`; never replace the local
  readable source with the obfuscated build.
- Use the Prometheus Playground `Minify` preset for the release. It renames
  locals and removes comments without virtualizing runtime code. Avoid the
  `Weak` VM preset: the simulated combat benchmark showed substantial overhead.
- Run the same syntax and behavior checks against both the readable source and
  the exact obfuscated artifact. Record the provider, settings, source/artifact
  hashes, and verification results in `release/manifest.json`.
- Publish the changed script and supporting project files before reporting completion. Keep `DersHood.lua` at the repository root so the existing loader URL stays valid.
- The local `DersHood/` directory maps to the GitHub repository root. Exclude executor settings, credentials, user attachments, unrelated workspace files, and temporary artifacts.
- Preserve unrelated remote changes. Read the current branch head and file contents before updates; use a fast-forward update with an expected-head check when publishing a commit.
- Verify the public raw URL serves the obfuscated release artifact, allowing CRLF/LF normalization. Use a cache-busting query for verification and retain it in `Loader.lua` and loader instructions.
- If publishing fails, report that the update remains local. Never claim the loadstring is updated until the remote content is verified.
- Relevant checks from this directory: `luac -p DersHood.lua`, `luac -p Fly.lua`, `luac -p Loader.lua`, `lua tests/esp_test.lua`, and `lua tests/fly_test.lua`.
