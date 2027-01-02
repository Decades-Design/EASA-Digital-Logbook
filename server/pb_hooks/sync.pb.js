/// <reference path="../pb_data/types.d.ts" />

// What the app asks of the server, beyond PocketBase's own sign-in. The work
// is in logbooks.js: PocketBase runs each handler on its own, so they can't
// share anything defined here.
//
// Two things are needed to do anything with a logbook: being signed in, and a
// proof that the device has its key unlocked. Someone who only got into the
// pilot's email can sign in with a code, but can't change or erase a logbook.

const path = "/api/sync";

// ---- Sign-up and forgotten password: the same code by email.

// An email that isn't known yet gets a pilot, so the answer never tells
// whether it has an account.
onRecordRequestOTPRequest((e) => {
  if (!e.record) {
    const pilot = new Record(e.collection);
    pilot.setEmail(e.requestInfo().body.email);
    pilot.setRandomPassword();
    e.app.save(pilot);
    e.record = pilot;
  }
  e.next();
}, "pilots");

// PocketBase's own reset and change of email have the pilot type the password
// into a web page, which would show it to the server.
onRecordRequestPasswordResetRequest((e) => {
  throw new ForbiddenError("Use a code by email.");
}, "pilots");
onRecordRequestEmailChangeRequest((e) => {
  throw new ForbiddenError("Change it in the app.");
}, "pilots");

// ---- Password

// How to turn the password into the sign-in secret, before signing in.
routerAdd("POST", `${path}/password/salt`, (e) =>
  require(`${__hooks}/logbooks.js`).salt(e),
);

// The key locked with the password, for whoever has the password.
routerAdd(
  "POST",
  `${path}/password/lock`,
  (e) => require(`${__hooks}/logbooks.js`).passwordLock(e),
  $apis.requireAuth("pilots"),
);

// ---- Logbooks

routerAdd(
  "GET",
  `${path}/logbooks`,
  (e) => require(`${__hooks}/logbooks.js`).list(e),
  $apis.requireAuth("pilots"),
);

// Starts an online copy, in place of the one named in `replaces`, if any.
routerAdd(
  "POST",
  `${path}/logbooks`,
  (e) => require(`${__hooks}/logbooks.js`).create(e),
  $apis.requireAuth("pilots"),
);

// Sets a new password. Opens the logbook again if it was closed.
routerAdd(
  "PUT",
  `${path}/logbooks/{id}/password`,
  (e) => require(`${__hooks}/logbooks.js`).setPassword(e),
  $apis.requireAuth("pilots"),
);

routerAdd(
  "PUT",
  `${path}/logbooks/{id}/code`,
  (e) => require(`${__hooks}/logbooks.js`).setCode(e),
  $apis.requireAuth("pilots"),
);

// Puts another key in place of the one a removed device knows, with every
// record locked again. Signs out every device.
routerAdd(
  "PUT",
  `${path}/logbooks/{id}/key`,
  (e) => require(`${__hooks}/logbooks.js`).setKey(e),
  $apis.requireAuth("pilots"),
);

// ---- Devices

routerAdd(
  "GET",
  `${path}/logbooks/{id}/devices`,
  (e) => require(`${__hooks}/logbooks.js`).devices(e),
  $apis.requireAuth("pilots"),
);

// A device says now and then that it is there. The list is what the app tells
// of itself: what keeps a removed device out is the new key.
routerAdd(
  "PUT",
  `${path}/logbooks/{id}/devices/{device}`,
  (e) => require(`${__hooks}/logbooks.js`).setDevice(e),
  $apis.requireAuth("pilots"),
);

routerAdd(
  "DELETE",
  `${path}/logbooks/{id}/devices/{device}`,
  (e) => require(`${__hooks}/logbooks.js`).removeDevice(e),
  $apis.requireAuth("pilots"),
);

// The key, from a device that has it to one the pilot is adding.
routerAdd(
  "PUT",
  `${path}/logbooks/{id}/handover`,
  (e) => require(`${__hooks}/logbooks.js`).giveKey(e),
  $apis.requireAuth("pilots"),
);

routerAdd(
  "GET",
  `${path}/handover`,
  (e) => require(`${__hooks}/logbooks.js`).takeKey(e),
  $apis.requireAuth("pilots"),
);

// ---- Another email

routerAdd(
  "POST",
  `${path}/email/code`,
  (e) => require(`${__hooks}/logbooks.js`).requestEmail(e),
  $apis.requireAuth("pilots"),
);

routerAdd(
  "POST",
  `${path}/email/confirm`,
  (e) => require(`${__hooks}/logbooks.js`).confirmEmail(e),
  $apis.requireAuth("pilots"),
);

// ---- Records

routerAdd(
  "GET",
  `${path}/logbooks/{id}/records`,
  (e) => require(`${__hooks}/logbooks.js`).download(e),
  $apis.requireAuth("pilots"),
);

routerAdd(
  "POST",
  `${path}/logbooks/{id}/records`,
  (e) => require(`${__hooks}/logbooks.js`).upload(e),
  $apis.requireAuth("pilots"),
);

// Deletes the account with everything in it, or without the proof closes it.
routerAdd(
  "DELETE",
  `${path}/account`,
  (e) => require(`${__hooks}/logbooks.js`).leave(e),
  $apis.requireAuth("pilots"),
);

cronAdd("cleanUp", "17 3 * * *", () =>
  require(`${__hooks}/logbooks.js`).cleanUp($app),
);
