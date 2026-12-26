use anyhow::{Context, Result};
use clap::Parser;
use serde::Serialize;

#[derive(Parser)]
struct Args {
    #[arg(long)]
    account: String,
    #[arg(required = true)]
    amounts: Vec<i64>,
}

#[derive(Serialize)]
struct Statement {
    account: String,
    balance: i64,
}

fn main() -> Result<()> {
    let args = Args::parse();
    let statement = Statement {
        account: args.account,
        balance: ledger_db::balance(&args.amounts).context("calculating balance")?,
    };
    println!("{}", serde_json::to_string(&statement)?);
    Ok(())
}
