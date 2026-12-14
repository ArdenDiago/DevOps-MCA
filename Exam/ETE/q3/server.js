const express = require("express");
const { MongoClient } = require("mongodb");

const PORT = process.env.PORT || 3000;
const MONGO_URL = process.env.MONGO_URL || "mongodb://mongo:27017/notes";

function createApp(notes) {
  const app = express();
  app.use(express.urlencoded({ extended: false }));

  app.get("/health", (req, res) => res.json({ status: "ok" }));

  app.get("/", async (req, res) => {
    const all = await notes.find().sort({ _id: -1 }).limit(20).toArray();
    const esc = (s) => s.replace(/[&<>"]/g, (c) => `&#${c.charCodeAt(0)};`);
    res.send(`<!doctype html><title>Notes</title><h1>Notes (Node.js + MongoDB)</h1>
<form method="post"><input name="text" required maxlength="200" aria-label="Note"> <button>Add</button></form>
<ul>${all.map((n) => `<li>${esc(n.text)}</li>`).join("")}</ul>`);
  });

  app.post("/", async (req, res) => {
    const text = String(req.body.text || "").trim().slice(0, 200);
    if (text) await notes.insertOne({ text });
    res.redirect("/");
  });

  return app;
}

async function main() {
  const client = await new MongoClient(MONGO_URL).connect();
  createApp(client.db().collection("notes")).listen(PORT, () =>
    console.log(`listening on :${PORT}`),
  );
  process.on("SIGTERM", () => client.close().then(() => process.exit(0)));
}

if (require.main === module) main();
module.exports = { createApp };
