const test = require("node:test");
const assert = require("node:assert");
const { createApp } = require("../server");

test("health endpoint responds", async () => {
  const server = createApp({}).listen(0);
  const res = await fetch(`http://127.0.0.1:${server.address().port}/health`);
  assert.deepStrictEqual(await res.json(), { status: "ok" });
  server.close();
});
