/**
 * CRT Journal only — Google Apps Script
 * Deploy as Web App. Paste the /exec URL into InpCrtSheetUrl.
 *
 * Writes the "CRT Journal" sheet without modifying unrelated tabs.
 */
var JOURNAL_NAME = "CRT Journal";
var CRT_JOURNAL_HEADER = [
  "#", "Time", "Id", "Side", "Bias", "Ret Bias", "Turtlesouper", "CISD", "CISD_TF",
  "CISDConfirmed", "KeyLvl", "Outcome", "EntryCST", "Comment"
];
var CRT_JOURNAL_OUTCOME_COL = 12; // 1-based Outcome
var CRT_JOURNAL_ENTRY_COL = 13;   // Entry time (CST/CDT) — beside Comment

function doGet(e) {
  // Browser: <your /exec URL>?action=refresh  → recolor Outcome (TP green / BE blue / SL red)
  //          <your /exec URL>?action=crt_journal_only
  var lock = null;
  var locked = false;
  try {
    var action = (e && e.parameter && e.parameter.action)
      ? String(e.parameter.action).toLowerCase()
      : "";
    var ssGet = SpreadsheetApp.getActiveSpreadsheet();
    if (action === "refresh" || action === "recolor") {
      lock = LockService.getScriptLock();
      locked = lock.tryLock(5000);
      if (!locked) throw new Error("CRT journal is busy; retry the request");
      var shRef = journalSheet_(ssGet);
      ensureJournalHeader_(shRef);
      refreshCrtJournal_(shRef);
      SpreadsheetApp.flush();
      return jsonOk_({ refreshed: true, via: "GET" });
    }
    if (action === "crt_journal_only" || action === "cleanup") {
      lock = LockService.getScriptLock();
      locked = lock.tryLock(5000);
      if (!locked) throw new Error("CRT journal is busy; retry the request");
      keepJournalOnly_(ssGet);
      ensureJournalHeader_(journalSheet_(ssGet));
      SpreadsheetApp.flush();
      return jsonOk_({ journalOnly: true, via: "GET" });
    }
  } catch (errGet) {
    return ContentService
      .createTextOutput(JSON.stringify({ ok: false, error: String(errGet) }))
      .setMimeType(ContentService.MimeType.JSON);
  } finally {
    if (locked) lock.releaseLock();
  }
  return ContentService.createTextOutput(
    "CRT Journal OK — deploy NEW version, then open ?action=refresh to recolor"
  );
}

function doPost(e) {
  var lock = null;
  var locked = false;
  try {
    var body = e.postData && e.postData.contents ? e.postData.contents : "{}";
    var data = JSON.parse(body);
    var ss = SpreadsheetApp.getActiveSpreadsheet();
    var action = String(data.action || "").toLowerCase();

    lock = LockService.getScriptLock();
    locked = lock.tryLock(5000);
    if (!locked) throw new Error("CRT journal is busy; retry the request");

    if (action === "crt_journal") {
      writeCrtJournal_(ss, data.row || []);
      SpreadsheetApp.flush();
      return jsonOk_();
    }
    if (action === "crt_journal_reset") {
      setupCrtJournal_(ss);
      SpreadsheetApp.flush();
      return jsonOk_({ cleared: true });
    }
    if (action === "crt_journal_only" || action === "cleanup") {
      ensureJournalHeader_(journalSheet_(ss));
      SpreadsheetApp.flush();
      return jsonOk_({ journalReady: true });
    }

    // Ignore legacy actions (crt / missed / ratpoison) — journal only.
    return jsonOk_({ ignored: action, journalReady: true });
  } catch (err) {
    return ContentService
      .createTextOutput(JSON.stringify({ ok: false, error: String(err) }))
      .setMimeType(ContentService.MimeType.JSON);
  } finally {
    if (locked) lock.releaseLock();
  }
}

function jsonOk_(extra) {
  var o = { ok: true };
  if (extra) {
    for (var k in extra) o[k] = extra[k];
  }
  return ContentService
    .createTextOutput(JSON.stringify(o))
    .setMimeType(ContentService.MimeType.JSON);
}

function isJournalName_(name) {
  var n = String(name || "").toLowerCase().replace(/\s+/g, " ").trim();
  return (n === "crt journal" || n === "crt_journal" || n === "crtjournal");
}

function keepJournalOnly_(ss) {
  // Find or create the journal tab.
  var sheets = ss.getSheets();
  var keep = null;
  for (var i = 0; i < sheets.length; i++) {
    if (sheets[i].getName() === JOURNAL_NAME || isJournalName_(sheets[i].getName())) {
      keep = sheets[i];
      if (keep.getName() !== JOURNAL_NAME)
        keep.setName(JOURNAL_NAME);
      break;
    }
  }
  if (!keep)
    keep = ss.insertSheet(JOURNAL_NAME);

  // Delete every other tab one-by-one (RatPoison, Missed, CRT, Sheet1, …).
  var guard = 0;
  while (ss.getSheets().length > 1 && guard++ < 80) {
    sheets = ss.getSheets();
    var removed = false;
    for (var j = 0; j < sheets.length; j++) {
      if (sheets[j].getSheetId() === keep.getSheetId())
        continue;
      if (sheets[j].getName() === JOURNAL_NAME)
        continue;
      try {
        ss.deleteSheet(sheets[j]);
        removed = true;
        break;
      } catch (delErr) {
        // Protected sheet — rename aside and continue.
        try {
          sheets[j].setName("_DELETE_ME_" + guard);
        } catch (renErr) {}
      }
    }
    if (!removed)
      break;
  }
}

function journalSheet_(ss) {
  var sh = ss.getSheetByName(JOURNAL_NAME);
  if (!sh) {
    var sheets = ss.getSheets();
    for (var i = 0; i < sheets.length; i++) {
      if (isJournalName_(sheets[i].getName())) {
        sh = sheets[i];
        break;
      }
    }
  }
  if (!sh) sh = ss.insertSheet(JOURNAL_NAME);
  return sh;
}

function ensureJournalHeader_(sh) {
  if (sh.getMaxColumns() < CRT_JOURNAL_HEADER.length)
    sh.insertColumnsAfter(sh.getMaxColumns(), CRT_JOURNAL_HEADER.length - sh.getMaxColumns());
  if (sh.getLastRow() === 0) {
    sh.appendRow(CRT_JOURNAL_HEADER);
  } else {
    sh.getRange(1, 1, 1, CRT_JOURNAL_HEADER.length).setValues([CRT_JOURNAL_HEADER]);
  }
}

function setupCrtJournal_(ss) {
  var sh = journalSheet_(ss);
  sh.clear();
  ensureJournalHeader_(sh);
}

function parseUtc_(raw) {
  var text = String(raw || "").trim();
  var m = text.match(/^(\d{4})\.(\d{2})\.(\d{2})\s+(\d{2}):(\d{2})(?::(\d{2}))?$/);
  if (!m) return null;
  var d = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], m[6] ? +m[6] : 0));
  if (isNaN(d.getTime())) return null;
  return d;
}

function centralFromUtc_(raw) {
  var d = parseUtc_(raw);
  if (!d) return String(raw || "").trim();
  var zone = Utilities.formatDate(d, "America/Chicago", "z");
  var clock = Utilities.formatDate(d, "America/Chicago", "yyyy-MM-dd h:mm:ss a");
  return clock + " " + zone;
}

function writeCrtJournal_(ss, row) {
  // row: Time, Id, Side, Bias, Ret Bias, Turtlesouper, CISD, CISD_TF,
  //      CISDConfirmed, KeyLvl, Outcome, EntryUtc, Comment
  if (!Array.isArray(row) || row.length !== 13 || !String(row[1] || "").trim())
    throw new Error("Invalid CRT journal row");
  var sh = journalSheet_(ss);
  ensureJournalHeader_(sh);
  var when = centralFromUtc_(row[0]);
  var entryCst = centralFromUtc_(row[11] || "");
  var id = String(row[1] || "");
  var out = [
    "",
    when,
    id,
    String(row[2] || ""),
    String(row[3] || ""),
    String(row[4] || ""),
    String(row[5] || ""),
    String(row[6] || ""),
    String(row[7] || ""),
    String(row[8] || ""),
    String(row[9] || ""),
    String(row[10] || ""),
    entryCst,
    String(row[12] || "")
  ];
  var idx = journalFindId_(sh, id);
  if (idx > 0) {
    sh.getRange(idx, 1, 1, CRT_JOURNAL_HEADER.length).setValues([out]);
  } else {
    sh.appendRow(out);
  }
  refreshCrtJournal_(sh);
}

function journalFindId_(sh, id) {
  if (!id) return -1;
  var last = sh.getLastRow();
  if (last < 2) return -1;
  var vals = sh.getRange(2, 3, last - 1, 1).getValues();
  for (var i = 0; i < vals.length; i++) {
    if (String(vals[i][0]) === id) return i + 2;
  }
  return -1;
}

function paintOutcomeCell_(cell, outcome) {
  var o = String(outcome || "").toLowerCase().replace(/^\s+|\s+$/g, "");
  cell.setFontWeight("bold");
  cell.setHorizontalAlignment("center");
  // TP = green, BE = blue, SL = red
  if (o.indexOf("tp1 hit") === 0 || o.indexOf("full tp") === 0 ||
      o.indexOf("tp hit") === 0 || o === "tp") {
    cell.setBackground("#2E7D32"); // green
    cell.setFontColor("#ffffff");
  } else if (o.indexOf("be") === 0 || o.indexOf("be ") === 0) {
    cell.setBackground("#1565C0"); // blue
    cell.setFontColor("#ffffff");
  } else if (o.indexOf("m1a sl") === 0) {
    cell.setBackground("#EF6C00"); // orange — M1A out, M1B still live
    cell.setFontColor("#ffffff");
  } else if (o.indexOf("sl hit") === 0 || o === "sl" || o.indexOf("sl ") === 0) {
    cell.setBackground("#C62828"); // red
    cell.setFontColor("#ffffff");
  } else {
    cell.setBackground(null);
    cell.setFontColor(null);
    cell.setFontWeight("normal");
  }
}

function refreshCrtJournal_(sh) {
  ensureJournalHeader_(sh);
  var last = sh.getLastRow();
  if (last < 2) return;

  var outCol = CRT_JOURNAL_OUTCOME_COL; // 12
  var outcomes = sh.getRange(2, outCol, last - 1, 1).getValues();
  var tradeRows = [];
  for (var i = 0; i < outcomes.length; i++) {
    var row = i + 2;
    var outcome = String(outcomes[i][0] || "");
    var ol = outcome.toLowerCase();
    if (ol === "" || ol === "block" || ol === "open") continue;

    tradeRows.push(row);
    sh.getRange(row, 1).setValue((tradeRows.length - 1) % 10 + 1);
    paintOutcomeCell_(sh.getRange(row, outCol), outcome);
  }
}

// Manual: Extensions → Apps Script → select refreshOutcomeColors → Run
// Paints TP green / BE blue / SL red without changing outcomes.
function refreshOutcomeColors() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sh = journalSheet_(ss);
  ensureJournalHeader_(sh);
  refreshCrtJournal_(sh);
}

// Manual menu helper: run once in the script editor to clean the spreadsheet.
function cleanupKeepCrtJournalOnly() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  keepJournalOnly_(ss);
  ensureJournalHeader_(journalSheet_(ss));
}
