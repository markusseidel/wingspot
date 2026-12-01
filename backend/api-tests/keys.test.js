// Which API key the Edge Functions use.
import assert from "node:assert/strict";
import { test } from "node:test";
import { pickKey } from "../supabase/functions/_shared/keys.ts";

test("the new key named default wins, otherwise the legacy key", () => {
  assert.equal(pickKey('{"default":"sb_secret_new"}', "legacy"), "sb_secret_new");
  assert.equal(pickKey(undefined, "legacy"), "legacy");
  assert.equal(pickKey("", "legacy"), "legacy");
  assert.equal(pickKey("{}", "legacy"), "legacy");
  assert.equal(pickKey('{"billing":"sb_secret_other"}', "legacy"), "legacy");
});
