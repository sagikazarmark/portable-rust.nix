use rusqlite::{Connection, Result};

pub fn balance(amounts: &[i64]) -> Result<i64> {
    let db = Connection::open_in_memory()?;
    db.execute("CREATE TABLE entries (amount INTEGER NOT NULL)", [])?;
    for amount in amounts {
        db.execute("INSERT INTO entries VALUES (?)", [amount])?;
    }
    db.query_row("SELECT SUM(amount) FROM entries", [], |row| row.get(0))
}

pub fn sqlite_version() -> &'static str {
    rusqlite::version()
}
