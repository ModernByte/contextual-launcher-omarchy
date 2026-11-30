// Contextual Launcher — atomic JSON persistence (Omarchy port).
//
// Mirrors noctalia/lib/store.luau. Atomic read/write for pins, lock, history.
// Schema versioned with a safe reset on corruption.

var Store = {};

var STORAGE_KEY = "contextual-launcher";

Store._read = function (key, def) {
  try {
    var raw = localStorage.getItem(STORAGE_KEY + ":" + key);
    if (raw === null || raw === undefined) return def;
    var parsed = JSON.parse(raw);
    return parsed === null || parsed === undefined ? def : parsed;
  } catch (e) {
    return def;
  }
};

Store._write = function (key, value) {
  try {
    localStorage.setItem(STORAGE_KEY + ":" + key, JSON.stringify(value));
    return true;
  } catch (e) {
    return false;
  }
};

Store.loadPins = function () {
  return Store._read("pins", {});
};

Store.savePins = function (pins) {
  return Store._write("pins", pins);
};

Store.loadLocked = function () {
  return Store._read("locked", null);
};

Store.saveLocked = function (pref) {
  return Store._write("locked", pref);
};

Store.clearLocked = function () {
  try { localStorage.removeItem(STORAGE_KEY + ":locked"); } catch (e) {}
  return true;
};

Store.loadMemory = function () {
  return Store._read("memory", {});
};

Store.saveMemory = function (memory) {
  return Store._write("memory", memory);
};

Store.clearMemory = function () {
  try { localStorage.removeItem(STORAGE_KEY + ":memory"); } catch (e) {}
  return true;
};

Store.loadHistory = function () {
  return Store._read("history", []);
};

Store.saveHistory = function (history) {
  return Store._write("history", history);
};

Store.clearHistory = function () {
  try { localStorage.removeItem(STORAGE_KEY + ":history"); } catch (e) {}
  return true;
};

Store.loadInbox = function () {
  return Store._read("inbox", []);
};

Store.saveInbox = function (inbox) {
  return Store._write("inbox", inbox);
};

Store.clearInbox = function () {
  try { localStorage.removeItem(STORAGE_KEY + ":inbox"); } catch (e) {}
  return true;
};

return Store;