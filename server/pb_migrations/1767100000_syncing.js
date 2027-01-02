/// <reference path="../pb_data/types.d.ts" />

// Everything the server keeps. No rule lets anyone but the superuser reach the
// collections directly: apps only use the routes in pb_hooks/sync.pb.js and
// the sign-in ones of PocketBase.
migrate(
  (app) => {
    // A new server has a "users" collection of its own, open to anyone.
    try {
      app.delete(app.findCollectionByNameOrId("users"));
    } catch (_) {}

    app.save(
      new Collection({
        type: "auth",
        name: "pilots",
        // Of all who sign in, only those who proved the email is theirs.
        authRule: "verified = true",
        passwordAuth: { enabled: true, identityFields: ["email"] },
        // Codes by email, for signing up and after a forgotten password.
        otp: {
          enabled: true,
          duration: 600,
          length: 8,
          emailTemplate: {
            subject: "Your {APP_NAME} code: {OTP}",
            body:
              "<p>Type this code in the app: <strong>{OTP}</strong></p>" +
              "<p>It works for 10 minutes. If you didn't ask for it, ignore " +
              "this email. The code alone can't open anyone's logbook.</p>",
          },
        },
        authAlert: { enabled: false },
        authToken: { duration: 90 * 24 * 3600 },
        fields: [
          // A change of email, until the code sent to the new one is entered.
          { type: "text", name: "newEmail", hidden: true },
          { type: "text", name: "newEmailCode", hidden: true },
          { type: "date", name: "newEmailUntil", hidden: true },
          { type: "number", name: "newEmailTries", onlyInt: true, hidden: true },
          { type: "autodate", name: "created", onCreate: true },
        ],
      }),
    );

    // A pilot has one open logbook at most. A closed one was replaced, or its
    // pilot left without the key; it is deleted 30 days later.
    app.save(
      new Collection({
        type: "base",
        name: "logbooks",
        fields: [
          {
            type: "relation",
            name: "pilot",
            required: true,
            maxSelect: 1,
            cascadeDelete: true,
            collectionId: app.findCollectionByNameOrId("pilots").id,
          },
          // SHA-256 of what only a device with the unlocked key can send.
          { type: "text", name: "proof", required: true, hidden: true },
          // Made from the key, and another one after the key is changed.
          { type: "text", name: "keyName", required: true },
          { type: "json", name: "passwordLock", maxSize: 2000 },
          { type: "json", name: "codeLock", maxSize: 2000 },
          // The key for a device that is being added, locked with the code it
          // shows. Good for a few minutes.
          { type: "json", name: "handover", maxSize: 2000 },
          { type: "date", name: "handoverUntil" },
          { type: "text", name: "epoch", required: true },
          { type: "number", name: "sequence", onlyInt: true },
          { type: "date", name: "closed" },
          { type: "autodate", name: "created", onCreate: true },
        ],
        indexes: [
          "CREATE UNIQUE INDEX idx_logbooks_open ON logbooks (pilot) WHERE closed = ''",
          "CREATE INDEX idx_logbooks_pilot ON logbooks (pilot)",
        ],
      }),
    );

    // The devices that sync, for the pilot to look through. What each is called
    // is locked like the logbook.
    app.save(
      new Collection({
        type: "base",
        name: "devices",
        fields: [
          {
            type: "relation",
            name: "logbook",
            required: true,
            maxSelect: 1,
            cascadeDelete: true,
            collectionId: app.findCollectionByNameOrId("logbooks").id,
          },
          { type: "text", name: "label", required: true, max: 2000 },
          { type: "date", name: "seen" },
          { type: "autodate", name: "created", onCreate: true },
        ],
        indexes: ["CREATE INDEX idx_devices_logbook ON devices (logbook)"],
      }),
    );

    app.save(
      new Collection({
        type: "base",
        name: "records",
        fields: [
          { type: "text", name: "logbook", required: true },
          { type: "text", name: "name", required: true },
          { type: "number", name: "sequence", onlyInt: true },
          { type: "number", name: "after", onlyInt: true },
          { type: "text", name: "box", required: true, max: 2000000 },
        ],
        indexes: [
          "CREATE UNIQUE INDEX idx_records_name ON records (logbook, name)",
          "CREATE INDEX idx_records_sequence ON records (logbook, sequence)",
        ],
      }),
    );

    // One row. Change its value after restoring a backup: see the README.
    const server = new Collection({
      type: "base",
      name: "server",
      fields: [{ type: "text", name: "epoch", required: true }],
    });
    app.save(server);
    const row = new Record(server);
    row.set("epoch", $security.randomString(8));
    app.save(row);

    const settings = app.settings();
    settings.meta.appName = "Quillog";
    settings.meta.senderName = "Quillog";
    settings.logs.maxDays = 7;
    settings.logs.logIP = false;
    settings.rateLimits.enabled = true;
    settings.rateLimits.rules = [
      new Object({ label: "pilots:requestOTP", maxRequests: 5, duration: 600 }),
      new Object({ label: "*:auth", maxRequests: 10, duration: 60 }),
      new Object({ label: "/api/sync/password/", maxRequests: 10, duration: 60 }),
      new Object({ label: "/api/sync/email/", maxRequests: 10, duration: 600 }),
      new Object({ label: "/api/", maxRequests: 300, duration: 10 }),
    ];
    app.save(settings);
  },
  (app) => {
    for (const name of ["server", "records", "devices", "logbooks", "pilots"]) {
      app.delete(app.findCollectionByNameOrId(name));
    }
  },
);
