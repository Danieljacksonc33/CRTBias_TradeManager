const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");

class Sheet {
  constructor(name, columns) {
    this.name = name;
    this.columns = columns;
    this.rows = [];
  }
  getName() { return this.name; }
  getMaxColumns() { return this.columns; }
  getLastRow() {
    for (let i = this.rows.length - 1; i >= 0; i--) {
      if (this.rows[i].some(value => value !== "" && value !== undefined)) return i + 1;
    }
    return 0;
  }
  insertColumnsAfter(after, count) {
    assert.equal(after, this.columns);
    this.columns += count;
  }
  appendRow(row) { this.rows.push([...row]); }
  deleteRow(row) { this.rows.splice(row - 1, 1); }
  getRange(row, column, rowCount = 1, columnCount = 1) {
    assert.ok(row >= 1 && column >= 1 && rowCount >= 1 && columnCount >= 1);
    assert.ok(column + columnCount - 1 <= this.columns, "range exceeds sheet width");
    const sheet = this;
    const get = (r, c) => (sheet.rows[r - 1] || [])[c - 1] ?? "";
    const put = (r, c, value) => {
      while (sheet.rows.length < r) sheet.rows.push([]);
      sheet.rows[r - 1][c - 1] = value;
    };
    return {
      getValue() { return get(row, column); },
      getValues() {
        return Array.from({ length: rowCount }, (_, r) =>
          Array.from({ length: columnCount }, (_, c) => get(row + r, column + c)));
      },
      setValue(value) { put(row, column, value); return this; },
      setValues(values) {
        assert.equal(values.length, rowCount);
        values.forEach((valuesRow, r) => {
          assert.equal(valuesRow.length, columnCount);
          valuesRow.forEach((value, c) => put(row + r, column + c, value));
        });
        return this;
      },
      setFontWeight() { return this; },
      setHorizontalAlignment() { return this; },
      setBackground() { return this; },
      setFontColor() { return this; }
    };
  }
}

const journal = new Sheet("CRT Journal", 16);
journal.rows.push(Array(15).fill("").concat("keep extra column"));
const other = new Sheet("Personal notes", 14);
other.rows.push(["keep this sheet"]);
const sheets = [journal, other];
const spreadsheet = {
  getSheets: () => sheets,
  getSheetByName: name => sheets.find(sheet => sheet.name === name),
  insertSheet: name => { const sheet = new Sheet(name, 14); sheets.push(sheet); return sheet; },
  deleteSheet: () => { throw new Error("ordinary writes must not delete sheets"); }
};
let busy = false;
let held = false;
let flushes = 0;
const context = {
  SpreadsheetApp: {
    getActiveSpreadsheet: () => spreadsheet,
    flush: () => { assert.ok(held, "flush must occur while the lock is held"); flushes++; }
  },
  LockService: { getScriptLock: () => ({
    tryLock: () => { if (busy || held) return false; held = true; return true; },
    releaseLock: () => { assert.ok(held); held = false; }
  }) },
  ContentService: {
    MimeType: { JSON: "json" },
    createTextOutput: text => ({ text, setMimeType() { return this; } })
  }
};
vm.createContext(context);
vm.runInContext(fs.readFileSync(path.join(__dirname, "..", "Dashboard",
                                        "GoogleSheet_AppsScript.gs"), "utf8"), context);
const post = data => JSON.parse(context.doPost({ postData: { contents: JSON.stringify(data) } }).text);
const row = ["time", "AUDNZD_3hr_123", "Sell", "Bearish", "Waiting", "Black",
             "yes", "15m", "yes", "FVG", "open", "", "Ready to enter"];

assert.equal(post({ action: "crt_journal", row }).ok, true);
assert.equal(journal.rows.length, 2);
assert.deepEqual(journal.rows[1].slice(1, 14), row);
assert.equal(journal.rows[0][15], "keep extra column");
assert.equal(sheets.length, 2);
assert.equal(held, false);

row[0] = "later";
row[10] = "Broker closed";
row[12] = "OTE1:2RR + OTE2:3RR = 5RR";
assert.equal(post({ action: "crt_journal", row }).ok, true);
assert.equal(journal.rows.length, 2, "same setup must be updated, not appended");
assert.deepEqual(journal.rows[1].slice(1, 14), row);
assert.equal(post({ action: "crt_journal_only" }).ok, true);
assert.equal(sheets.length, 2);
assert.equal(flushes, 3);
journal.appendRow(["", "block", "legacy", "", "", "", "", "", "", "", "", "open"]);

row[10] = "SL Hit";
row[12] = "runner stopped";
assert.equal(post({ action: "crt_journal", row }).ok, true);
assert.equal(journal.rows[1][11], "SL Hit");
assert.equal(journal.rows[1][13], "runner stopped");
assert.equal(journal.rows[2][2], "legacy", "refresh must retain historical rows");
assert.equal(post({ action: "crt_journal", row: ["short"] }).ok, false);
assert.equal(held, false);

busy = true;
assert.equal(post({ action: "crt_journal", row }).ok, false);
assert.equal(journal.rows.length, 3);
assert.equal(held, false);
console.log("Google Sheet journal tests passed.");
