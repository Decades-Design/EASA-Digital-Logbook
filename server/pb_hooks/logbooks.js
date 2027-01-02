/// <reference path="../pb_data/types.d.ts" />

const daysKept = 30;
const minutesValid = 10;
const maxDevices = 50;
const pageSize = 1000;
const maxRecords = 200000;
const maxBytes = 200 * 1000 * 1000;

// ---- Reading requests

function text(body, name, pattern) {
  const value = body[name];
  if (typeof value !== "string" || !pattern.test(value)) {
    throw new BadRequestError(`Bad ${name}.`);
  }
  return value;
}

const secretPattern = /^[A-Za-z0-9+/_=-]{43,44}$/;
const idPattern = /^[a-z0-9]{15}$/;
const namePattern = /^[A-Za-z0-9_-]{32}$/;
const emailPattern = /^[^@\s]+@[^@\s]+$/;
const base64Pattern = /^[A-Za-z0-9+/_=-]*$/;

/** A key locked by the app: passed on as it is, but nothing else is stored. */
function lock(body, name) {
  const value = body[name];
  if (
    !value ||
    !base64Pattern.test(value.salt) ||
    !base64Pattern.test(value.box) ||
    value.box.length > 500 ||
    value.salt.length > 100 ||
    !Number.isInteger(value.passes) ||
    !Number.isInteger(value.memory)
  ) {
    throw new BadRequestError(`Bad ${name}.`);
  }
  const { salt, passes, memory, box } = value;
  return { salt, passes, memory, box };
}

function whole(value, name) {
  const number = Number(value);
  if (value === "" || !Number.isSafeInteger(number) || number < 0) {
    throw new BadRequestError(`Bad ${name}.`);
  }
  return number;
}

function json(record, field) {
  const value = JSON.parse(record.getString(field) || "null");
  return value;
}

// ---- Finding logbooks

function openLogbook(app, pilot) {
  return app.findRecordsByFilter(
    "logbooks",
    "pilot = {:pilot} && closed = ''",
    "",
    1,
    0,
    { pilot: pilot.id },
  )[0];
}

/**
 * The logbook in the path, for a device that has its key. The same answer
 * whether it doesn't exist, is someone else's or the proof is wrong.
 */
function proven(app, e, id = e.request.pathValue("id")) {
  const proof = $security.sha256(e.request.header.get("Logbook-Proof"));
  let logbook;
  try {
    logbook = app.findRecordById("logbooks", id);
  } catch (_) {}
  if (
    !logbook ||
    logbook.getString("pilot") !== e.auth.id ||
    !$security.equal(proof, logbook.getString("proof"))
  ) {
    throw new ForbiddenError("Not your logbook, or not its key.");
  }
  return logbook;
}

function provenOpen(app, e, id) {
  const logbook = proven(app, e, id);
  if (logbook.getString("closed") !== "") {
    throw new ForbiddenError("This logbook was replaced.");
  }
  return logbook;
}

function inMinutes(minutes) {
  return new DateTime().add(minutes * 60 * 1e9);
}

function isPast(time) {
  return time.isZero() || time.before(new DateTime());
}

function epoch(app, logbook) {
  const server = app.findRecordsByFilter("server", "id != ''", "", 1, 0)[0];
  return `${server.getString("epoch")}-${logbook.getString("epoch")}`;
}

function close(app, logbook) {
  logbook.set("closed", new DateTime());
  // Useless without the password's sign-in secret, which the pilot now has
  // another of.
  logbook.set("passwordLock", null);
  app.save(logbook);
}

function erase(app, logbook) {
  app
    .db()
    .newQuery("DELETE FROM records WHERE logbook = {:logbook}")
    .bind({ logbook: logbook.id })
    .execute();
  app.delete(logbook);
}

/** Tells the pilot of something that a thief of their email could have done. */
function notify(app, pilot, subject, message, to = pilot.email()) {
  try {
    const meta = app.settings().meta;
    app.newMailClient().send(
      new MailerMessage({
        from: { address: meta.senderAddress, name: meta.senderName },
        to: [{ address: to }],
        subject: `${meta.appName}: ${subject}`,
        text: message,
      }),
    );
  } catch (error) {
    app.logger().error("Could not send an email", "error", `${error}`);
  }
}

// ---- Routes. See sync.pb.js.

function salt(e) {
  const email = text(e.requestInfo().body, "email", emailPattern);
  const collection = e.app.findCollectionByNameOrId("pilots");
  // For an email without a password, the same made-up salt every time, so that
  // the answer doesn't tell.
  let salt = $security
    .hs256(email.toLowerCase(), collection.authToken.secret)
    .substring(0, 32)
    .match(/../g)
    .map((byte) => parseInt(byte, 16));
  salt = toBase64(salt);
  let passes = 3;
  let memory = 64 * 1024 * 1024;
  try {
    const pilot = e.app.findAuthRecordByEmail("pilots", email);
    const logbook = openLogbook(e.app, pilot);
    if (logbook) ({ salt, passes, memory } = json(logbook, "passwordLock"));
  } catch (_) {}
  return e.json(200, { salt, passes, memory });
}

function toBase64(bytes) {
  const letters =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  let result = "";
  for (let i = 0; i < bytes.length; i += 3) {
    const [a, b, c] = [bytes[i], bytes[i + 1], bytes[i + 2]];
    result += letters[a >> 2] + letters[((a & 3) << 4) | ((b ?? 0) >> 4)];
    result +=
      b === undefined ? "=" : letters[((b & 15) << 2) | ((c ?? 0) >> 6)];
    result += c === undefined ? "=" : letters[c & 63];
  }
  return result;
}

function passwordLock(e) {
  const secret = text(e.requestInfo().body, "signInSecret", secretPattern);
  const logbook = openLogbook(e.app, e.auth);
  // Not for someone who came in with a code from the email: they could try
  // passwords on it for as long as they like.
  if (!logbook || !e.auth.validatePassword(secret)) {
    throw new ForbiddenError("Wrong password.");
  }
  return e.json(200, {
    id: logbook.id,
    lock: json(logbook, "passwordLock"),
  });
}

function list(e) {
  const logbooks = e.app.findRecordsByFilter(
    "logbooks",
    "pilot = {:pilot}",
    "-created",
    0,
    0,
    { pilot: e.auth.id },
  );
  return e.json(200, {
    logbooks: logbooks.map((logbook) => ({
      id: logbook.id,
      created: logbook.getString("created"),
      closed: logbook.getString("closed") || null,
      keyName: logbook.getString("keyName"),
      codeLock: json(logbook, "codeLock"),
    })),
  });
}

function create(e) {
  const body = e.requestInfo().body;
  const id = text(body, "id", idPattern);
  const keyName = text(body, "keyName", namePattern);
  const proof = text(body, "proof", secretPattern);
  const secret = text(body, "signInSecret", secretPattern);
  const passwordLock = lock(body, "passwordLock");
  const codeLock = lock(body, "codeLock");
  const replaces = body.replaces ?? null;

  let conflict = false;
  let pilot;
  e.app.runInTransaction((app) => {
    pilot = app.findRecordById("pilots", e.auth.id);
    const open = openLogbook(app, pilot);
    if ((open?.id ?? null) !== replaces) {
      conflict = true;
      return;
    }
    if (open) close(app, open);
    const logbook = new Record(app.findCollectionByNameOrId("logbooks"));
    logbook.set("id", id);
    logbook.set("pilot", pilot.id);
    logbook.set("proof", $security.sha256(proof));
    logbook.set("keyName", keyName);
    logbook.set("passwordLock", passwordLock);
    logbook.set("codeLock", codeLock);
    logbook.set("epoch", $security.randomString(8));
    app.save(logbook);
    pilot.setPassword(secret);
    app.save(pilot);
  });
  if (conflict) {
    throw new ApiError(409, "There is another logbook online.", {});
  }
  if (replaces) {
    notify(
      e.app,
      pilot,
      "a new online copy was started",
      "A new online copy of your logbook was started, without the key to the " +
        `old one. The old copy is kept for ${daysKept} days, and your ` +
        "recovery code still opens it. The logbook on your devices hasn't " +
        "changed.\n\nIf this wasn't you, someone can read your email. Change " +
        "its password first, then open the old copy in the app.",
    );
  }
  // Changing the password signed everyone out, this device too.
  return $apis.recordAuthResponse(e, pilot, "", null);
}

function setPassword(e) {
  const body = e.requestInfo().body;
  const secret = text(body, "signInSecret", secretPattern);
  const passwordLock = lock(body, "passwordLock");
  let pilot;
  e.app.runInTransaction((app) => {
    const logbook = proven(app, e);
    pilot = app.findRecordById("pilots", e.auth.id);
    const open = openLogbook(app, pilot);
    if (open && open.id !== logbook.id) close(app, open);
    logbook.set("closed", "");
    logbook.set("passwordLock", passwordLock);
    app.save(logbook);
    // The others are signed out now, and come back to the list with the new
    // password.
    forgetDevices(app, logbook, body.device);
    pilot.setPassword(secret);
    app.save(pilot);
  });
  notify(
    e.app,
    pilot,
    "your password was changed",
    "The password of your account was changed on a device that has the key to " +
      "your logbook. Your other devices have to sign in again.\n\nIf this " +
      "wasn't you, someone has one of your devices or your recovery code.",
  );
  return $apis.recordAuthResponse(e, pilot, "", null);
}

function setCode(e) {
  const codeLock = lock(e.requestInfo().body, "codeLock");
  e.app.runInTransaction((app) => {
    const logbook = proven(app, e);
    logbook.set("codeLock", codeLock);
    app.save(logbook);
  });
  return e.noContent(204);
}

/**
 * Everything locked with a new key, in one step: the old one is worth nothing
 * afterwards. Answers 409 like an upload if the app hadn't seen it all.
 */
function setKey(e) {
  const body = e.requestInfo().body;
  const proof = text(body, "proof", secretPattern);
  const keyName = text(body, "keyName", namePattern);
  const secret = text(body, "signInSecret", secretPattern);
  const passwordLock = lock(body, "passwordLock");
  const codeLock = lock(body, "codeLock");
  const expected = whole(body.expected, "expected");
  const records = readRecords(body);
  let pilot;
  let done = false;
  e.app.runInTransaction((app) => {
    const logbook = provenOpen(app, e);
    if (!isCurrent(app, logbook, expected, body.epoch)) return;
    app
      .db()
      .newQuery("DELETE FROM records WHERE logbook = {:logbook}")
      .bind({ logbook: logbook.id })
      .execute();
    logbook.set("proof", $security.sha256(proof));
    logbook.set("keyName", keyName);
    logbook.set("passwordLock", passwordLock);
    logbook.set("codeLock", codeLock);
    logbook.set("handover", null);
    store(app, logbook, records, expected);
    forgetDevices(app, logbook);
    pilot = app.findRecordById("pilots", e.auth.id);
    pilot.setPassword(secret);
    app.save(pilot);
    done = true;
  });
  if (!done) throw new ApiError(409, "There is something newer.", {});
  notify(
    e.app,
    pilot,
    "a device was removed",
    "A device was removed from your account, and your logbook has a new key. " +
      "Your other devices have to sign in again, and your old recovery code " +
      "no longer works.\n\nIf this wasn't you, someone has one of your " +
      "devices or your recovery code.",
  );
  return $apis.recordAuthResponse(e, pilot, "", null);
}

// ---- Devices

function devicesOf(app, logbook) {
  return app.findRecordsByFilter(
    "devices",
    "logbook = {:logbook}",
    "-seen",
    0,
    0,
    { logbook: logbook.id },
  );
}

function forgetDevices(app, logbook, except) {
  for (const device of devicesOf(app, logbook)) {
    if (device.id !== except) app.delete(device);
  }
}

function devices(e) {
  const list = devicesOf(e.app, proven(e.app, e));
  return e.json(200, {
    devices: list.map((device) => ({
      id: device.id,
      label: device.getString("label"),
      created: device.getString("created"),
      seen: device.getString("seen"),
    })),
  });
}

function setDevice(e) {
  const id = text({ id: e.request.pathValue("device") }, "id", idPattern);
  const label = text(e.requestInfo().body, "label", base64Pattern);
  let another = false;
  e.app.runInTransaction((app) => {
    const logbook = provenOpen(app, e);
    const known = devicesOf(app, logbook);
    let device = known.find((device) => device.id === id);
    if (!device) {
      if (known.length >= maxDevices) app.delete(known[known.length - 1]);
      another = known.length > 0;
      device = new Record(app.findCollectionByNameOrId("devices"));
      device.set("id", id);
      device.set("logbook", logbook.id);
      // It has the key now.
      logbook.set("handover", null);
      app.save(logbook);
    }
    device.set("label", label);
    device.set("seen", new DateTime());
    app.save(device);
  });
  if (another) {
    notify(
      e.app,
      e.auth,
      "another device syncs your logbook",
      "Another device has signed in to your account and now syncs your " +
        "logbook. You can see all of them in the app: Settings, Syncing, " +
        "Your devices.\n\nIf this wasn't you, remove it there.",
    );
  }
  return e.noContent(204);
}

/** For a device that signs out. It still knows the key: see [setKey]. */
function removeDevice(e) {
  const device = devicesOf(e.app, proven(e.app, e)).find(
    (device) => device.id === e.request.pathValue("device"),
  );
  if (device) e.app.delete(device);
  return e.noContent(204);
}

function giveKey(e) {
  const handover = lock(e.requestInfo().body, "lock");
  e.app.runInTransaction((app) => {
    const logbook = provenOpen(app, e);
    logbook.set("handover", handover);
    logbook.set("handoverUntil", inMinutes(minutesValid));
    app.save(logbook);
  });
  return e.noContent(204);
}

/**
 * For whoever got in with a code by email, so for a thief of that too. Only the
 * code on the screen of the pilot's own new device opens it.
 */
function takeKey(e) {
  const logbook = openLogbook(e.app, e.auth);
  const ready = logbook && !isPast(logbook.getDateTime("handoverUntil"));
  return e.json(200, {
    id: logbook?.id ?? null,
    lock: ready ? json(logbook, "handover") : null,
  });
}

// ---- Another email

function emailCode(pilot, code) {
  return $security.sha256(`${pilot.id} ${code}`);
}

function requestEmail(e) {
  const email = text(e.requestInfo().body, "email", emailPattern);
  const code = $security.randomStringWithAlphabet(8, "0123456789");
  let pilot;
  let taken = false;
  e.app.runInTransaction((app) => {
    provenOpen(app, e, openLogbook(app, e.auth)?.id ?? "");
    pilot = app.findRecordById("pilots", e.auth.id);
    let other;
    try {
      other = app.findAuthRecordByEmail("pilots", email);
    } catch (_) {}
    if (other && other.id !== pilot.id) {
      const used = app.countRecords(
        "logbooks",
        $dbx.hashExp({ pilot: other.id }),
      );
      // One without a logbook only ever asked for a code.
      if (used > 0) taken = true;
      else app.delete(other);
    }
    pilot.set("newEmail", email);
    pilot.set("newEmailCode", taken ? "" : emailCode(pilot, code));
    pilot.set("newEmailUntil", inMinutes(minutesValid));
    pilot.set("newEmailTries", 0);
    app.save(pilot);
  });
  // The app gets the same answer either way, and never learns who else has an
  // account.
  notify(
    e.app,
    pilot,
    taken ? "this email has an account already" : `your code: ${code}`,
    taken
      ? "Someone wants to use this email for another account, but it already " +
          "has one. Nothing has changed. To use it for the other account, " +
          "delete this one first."
      : `Type this code in the app to use this email for your account: ` +
          `${code}\n\nIt works for ${minutesValid} minutes. If you didn't ask ` +
          "for it, ignore this email.",
    email,
  );
  return e.noContent(204);
}

function confirmEmail(e) {
  const code = text(e.requestInfo().body, "code", /^\d{8}$/);
  let pilot;
  let before;
  let right = false;
  e.app.runInTransaction((app) => {
    provenOpen(app, e, openLogbook(app, e.auth)?.id ?? "");
    pilot = app.findRecordById("pilots", e.auth.id);
    const tries = pilot.getInt("newEmailTries") + 1;
    right =
      tries <= 5 &&
      !isPast(pilot.getDateTime("newEmailUntil")) &&
      $security.equal(pilot.getString("newEmailCode"), emailCode(pilot, code));
    if (right) {
      before = pilot.email();
      pilot.setEmail(pilot.getString("newEmail"));
      pilot.set("newEmail", "");
      pilot.set("newEmailCode", "");
      pilot.set("newEmailUntil", "");
      // Signs out the other devices, as a new password does.
      pilot.refreshTokenKey();
      forgetDevices(app, openLogbook(app, pilot), e.requestInfo().body.device);
    }
    pilot.set("newEmailTries", right ? 0 : tries);
    app.save(pilot);
  });
  if (!right) throw new BadRequestError("Wrong code.");
  notify(
    e.app,
    pilot,
    "your email was changed",
    `Your account now uses ${pilot.email()} instead of this email. Your other ` +
      "devices have to sign in again with it.\n\nIf this wasn't you, someone " +
      "has one of your devices.",
    before,
  );
  return $apis.recordAuthResponse(e, pilot, "", null);
}

// ---- Records

/**
 * Up to a page of the records changed after `after`, oldest change first. The
 * app asks on from the last one's sequence while there is `more`. A record
 * changed meanwhile comes once more, later.
 */
function download(e) {
  const after = whole(e.requestInfo().query["after"] ?? "0", "after");
  let answer;
  e.app.runInTransaction((app) => {
    const logbook = proven(app, e);
    const rows = arrayOf(
      new DynamicModel({ name: "", sequence: 0, after: 0, box: "" }),
    );
    app
      .db()
      .newQuery(
        "SELECT name, sequence, after, box FROM records " +
          "WHERE logbook = {:logbook} AND sequence > {:after} " +
          "ORDER BY sequence LIMIT {:limit}",
      )
      .bind({ logbook: logbook.id, after, limit: pageSize + 1 })
      .all(rows);
    answer = {
      epoch: epoch(app, logbook),
      sequence: logbook.getInt("sequence"),
      closed: logbook.getString("closed") !== "",
      more: rows.length > pageSize,
      records: rows.slice(0, pageSize).map((row) => ({
        name: row.name,
        sequence: row.sequence,
        after: row.after,
        box: row.box,
      })),
    };
  });
  return e.json(200, answer);
}

function readRecords(body) {
  if (!Array.isArray(body.records)) throw new BadRequestError("Bad records.");
  const names = new Set();
  return body.records.map((record) => {
    const name = text(record, "name", namePattern);
    if (names.has(name)) throw new BadRequestError("The same record twice.");
    names.add(name);
    return { name, box: text(record, "box", /^[A-Za-z0-9+/=]{1,2000000}$/) };
  });
}

function isCurrent(app, logbook, expected, known) {
  return (
    logbook.getInt("sequence") === expected && epoch(app, logbook) === known
  );
}

/**
 * Stores all the records, or none and answers 409 if there is anything newer
 * than `expected`, or if the server was restored since `epoch`.
 */
function upload(e) {
  const body = e.requestInfo().body;
  const expected = whole(body.expected, "expected");
  const records = readRecords(body);

  let sequence = null;
  // PocketBase runs these one after another, so nothing gets in between.
  e.app.runInTransaction((app) => {
    const logbook = provenOpen(app, e);
    if (!isCurrent(app, logbook, expected, body.epoch)) return;
    sequence = store(app, logbook, records, expected);
  });
  if (sequence === null) throw new ApiError(409, "There is something newer.", {});
  return e.json(200, { sequence });
}

/** Returns the new sequence. */
function store(app, logbook, records, expected) {
  const insert = app.db().newQuery(
    "INSERT INTO records (logbook, name, sequence, after, box) " +
      "VALUES ({:logbook}, {:name}, {:sequence}, {:after}, {:box}) " +
      "ON CONFLICT (logbook, name) DO UPDATE SET " +
      "sequence = excluded.sequence, after = excluded.after, " +
      "box = excluded.box",
  );
  let next = expected;
  for (const { name, box } of records) {
    insert
      .bind({
        logbook: logbook.id,
        name,
        sequence: ++next,
        after: expected,
        box,
      })
      .execute();
  }
  const size = new DynamicModel({ records: 0, bytes: 0 });
  app
    .db()
    .newQuery(
      "SELECT count(*) records, coalesce(sum(length(box)), 0) bytes " +
        "FROM records WHERE logbook = {:logbook}",
    )
    .bind({ logbook: logbook.id })
    .one(size);
  if (size.records > maxRecords || size.bytes > maxBytes) {
    throw new ApiError(413, "The logbook is too large.", {});
  }
  logbook.set("sequence", next);
  app.save(logbook);
  return next;
}

/**
 * Deletes the account. What the device can't show the key of is only closed,
 * and goes with the account 30 days later: it may be a thief of the email who
 * asks.
 */
function leave(e) {
  const pilot = e.auth;
  let deleted = false;
  e.app.runInTransaction((app) => {
    const open = openLogbook(app, pilot);
    const proof = $security.sha256(e.request.header.get("Logbook-Proof"));
    if (open && $security.equal(proof, open.getString("proof"))) {
      erase(app, open);
    } else if (open) {
      close(app, open);
    }
    const left = app.countRecords(
      "logbooks",
      $dbx.hashExp({ pilot: pilot.id }),
    );
    if (left === 0) {
      app.delete(app.findRecordById("pilots", pilot.id));
      deleted = true;
    }
  });
  if (deleted) return e.json(200, { deleted: true });
  notify(
    e.app,
    pilot,
    "your account will be deleted",
    `Your account and the online copy of your logbook will be deleted in ` +
      `${daysKept} days. The logbook on your devices stays.\n\nTo keep them, ` +
      "sign in with a code by email before then and open the logbook with " +
      "your recovery code. If this wasn't you, someone can read your email.",
  );
  return e.json(200, { deleted: false, daysKept });
}

/** Deletes what was closed long ago, and accounts nothing is left of. */
function cleanUp(app) {
  const old = app.findRecordsByFilter(
    "logbooks",
    "closed != '' && closed < {:before}",
    "",
    0,
    0,
    { before: new DateTime().addDate(0, 0, -daysKept).string() },
  );
  for (const logbook of old) {
    app.runInTransaction((tx) => erase(tx, logbook));
  }
  const empty = app.findRecordsByFilter(
    "pilots",
    "created < {:before} && logbooks_via_pilot.id = ''",
    "",
    0,
    0,
    { before: new DateTime().addDate(0, 0, -1).string() },
  );
  for (const pilot of empty) app.delete(pilot);
}

module.exports = {
  salt,
  passwordLock,
  list,
  create,
  setPassword,
  setCode,
  setKey,
  devices,
  setDevice,
  removeDevice,
  giveKey,
  takeKey,
  requestEmail,
  confirmEmail,
  download,
  upload,
  leave,
  cleanUp,
};
