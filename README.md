# Supermarket Sales & Inventory Database

A MySQL database for recording sales, tracking inventory and reporting on customer activity. The schema preserves the price charged at checkout even if the catalog price changes later. Cancelling a sale restores stock.

**MySQL 8.0.16+ · InnoDB · SQL · MySQL Workbench**

[Entity–relationship diagram](01_ERD_Submission.pdf) · [Schema and seed data](02_SQL_Creation_Schema.sql) · [Queries and operations](03_SQL_Database_Operations.sql) · [Project report](Report.pdf)

## Example result

Which products sold the most units in each category? Query **Q21** sums units from completed orders and uses `DENSE_RANK()` within each category. Both Bread Loaf and Croissant Pack sold 19 units, so the report keeps both Bakery leaders.

![Actual MySQL Workbench output for Q21 showing the two Bakery products tied at 19 units](docs/results.png)

## Run the sample database

1. Open MySQL Workbench on a fresh local MySQL 8.0.16+ instance. Check that `supermarket_course_submission` does not already exist.
2. Run [02_SQL_Creation_Schema.sql](02_SQL_Creation_Schema.sql) **once** in full. It creates the schema, loads sample records and runs integrity checks.
3. Open [03_SQL_Database_Operations.sql](03_SQL_Database_Operations.sql) and select the new schema. Run Q01–Q25 before the operation demos to reproduce the report. To inspect the example above, place the cursor in Q21 and press Ctrl+Enter.
4. Run the operation and foreign-key examples one complete block at a time, including any delimiter statements. They modify the sample data. Use a clean instance to repeat the demonstration.

## Design decisions

| Question | Implementation |
| --- | --- |
| Where do customer details live? | A profile shares its primary key with the customer record. |
| How is a sale represented? | Each order has detail lines with product, quantity and sale-time unit price. |
| How are totals calculated? | The `order_totals` view calculates subtotals and applies the order discount. |
| How do staff update stock? | Stored procedures cover order placement, cancellation and restocking. |

The design uses eight tables, four triggers and six business procedures. The reporting script includes joins, subqueries, aggregation and window functions.

## My contribution

I defined the business rules, designed the ERD and relational schema, and specified how updates and deletions should affect related records. I also helped with the operations script, prepared the report and reviewed the SQL against the design with my team.
