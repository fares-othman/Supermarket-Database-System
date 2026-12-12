-- SQL for Database Operations | Requirements 3 and 4 | MySQL 8 / InnoDB
-- First run 02_SQL_Creation_Schema.sql successfully.
-- Run the 25 reports FIRST (Q01-Q25), then the operations below ONCE.
-- To capture a single report: place cursor within its SELECT and press Ctrl+Enter.
-- For demos, select a complete OP/FK block (including DELIMITER lines where present).
-- Never execute operation demos twice against the same data.
USE supermarket_course_submission;
SET SESSION foreign_key_checks = 1;
SET SESSION sql_mode = 'ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ENGINE_SUBSTITUTION';

-- =====================================================================
-- 04_reports.sql
USE supermarket_course_submission;
-- Q01: Which customers completed a purchase, and how much did each order cost?
SELECT 'Q01' AS report_id, c.full_name, t.order_id, t.total
FROM customers c INNER JOIN order_totals t ON c.customer_id=t.customer_id
WHERE t.status='COMPLETED' ORDER BY t.order_id;

-- Q02: Which customers have never placed an order?
SELECT 'Q02' AS report_id, c.customer_id,c.full_name FROM customers c
LEFT JOIN orders o ON c.customer_id=o.customer_id
WHERE o.order_id IS NULL ORDER BY c.customer_id;

-- Q03: Which products have never appeared in a sale?
SELECT 'Q03' AS report_id, p.product_id,p.product_name FROM order_details d
RIGHT JOIN products p ON d.product_id=p.product_id
WHERE d.order_id IS NULL ORDER BY p.product_id;

-- Q04: Who manages each employee?
SELECT 'Q04' AS report_id, e.full_name AS employee,m.full_name AS manager
FROM employees e LEFT JOIN employees m ON e.manager_id=m.employee_id
ORDER BY e.employee_id;

-- Q05: Which completed discounted orders were handled by cashiers in November?
SELECT 'Q05' AS report_id, o.order_id,c.full_name,e.full_name AS cashier,o.discount
FROM orders o JOIN customers c ON o.customer_id=c.customer_id
JOIN employees e ON o.employee_id=e.employee_id
WHERE o.status='COMPLETED' AND o.discount>0 AND e.job_title='Cashier'
AND o.order_date>='2026-11-01' AND o.order_date<'2026-12-01'
ORDER BY o.order_id;

-- Q06: How many completed orders and how much net revenue were recorded each month?
SELECT 'Q06' AS report_id, SUBSTR(order_date,1,7) AS sales_month,COUNT(*) AS orders,ROUND(SUM(total),2) AS revenue
FROM order_totals WHERE status='COMPLETED' GROUP BY SUBSTR(order_date,1,7)
ORDER BY sales_month;

-- Q07: How many units were sold in each category?
SELECT 'Q07' AS report_id, c.category_name,COALESCE(SUM(CASE WHEN o.status='COMPLETED' THEN d.quantity ELSE 0 END),0) AS units
FROM categories c LEFT JOIN products p ON c.category_id=p.category_id
LEFT JOIN order_details d ON p.product_id=d.product_id
LEFT JOIN orders o ON d.order_id=o.order_id
GROUP BY c.category_id,c.category_name ORDER BY units DESC,c.category_name;

-- Q08: What is the average current price in each category?
SELECT 'Q08' AS report_id, c.category_name,ROUND(AVG(p.price),2) AS avg_price
FROM categories c JOIN products p ON c.category_id=p.category_id
GROUP BY c.category_id,c.category_name ORDER BY c.category_name;

-- Q09: What is the highest current price in each category?
SELECT 'Q09' AS report_id, c.category_name,MAX(p.price) AS max_price
FROM categories c JOIN products p ON c.category_id=p.category_id
GROUP BY c.category_id,c.category_name ORDER BY c.category_name;

-- Q10: What is the lowest current price in each category?
SELECT 'Q10' AS report_id, c.category_name,MIN(p.price) AS min_price
FROM categories c JOIN products p ON c.category_id=p.category_id
GROUP BY c.category_id,c.category_name ORDER BY c.category_name;

-- Q11: Which customers have at least five completed orders?
SELECT 'Q11' AS report_id, c.full_name,COUNT(*) AS order_count FROM customers c
JOIN orders o ON c.customer_id=o.customer_id
WHERE o.status='COMPLETED'
GROUP BY c.customer_id,c.full_name HAVING COUNT(*)>=5
ORDER BY order_count DESC,c.full_name;

-- Q12: Which products are priced above their own category average?
SELECT 'Q12' AS report_id, p.product_name,p.price,c.category_name
FROM products p JOIN categories c ON p.category_id=c.category_id
WHERE p.price>(SELECT AVG(x.price) FROM products x WHERE x.category_id=p.category_id)
ORDER BY c.category_name,p.price DESC;

-- Q13: What are the two highest price levels (including ties) in each category?
SELECT 'Q13' AS report_id, category_name,product_name,price,price_rank FROM (
    SELECT c.category_name,p.product_name,p.price,
           DENSE_RANK() OVER (PARTITION BY p.category_id ORDER BY p.price DESC) AS price_rank
    FROM products p JOIN categories c ON p.category_id=c.category_id
) ranked WHERE price_rank<=2 ORDER BY category_name,price_rank,product_name;

-- Q14: Which products have the lowest price in their category (including ties)?
SELECT 'Q14' AS report_id, c.category_name,p.product_name,p.price FROM products p
JOIN categories c ON p.category_id=c.category_id
WHERE p.price=(SELECT MIN(x.price) FROM products x WHERE x.category_id=p.category_id)
ORDER BY c.category_name,p.product_name;

-- Q15: How can customers be classified by lifetime completed spending?
SELECT 'Q15' AS report_id, c.full_name,ROUND(COALESCE(SUM(t.total),0),2) AS spending,
CASE WHEN COALESCE(SUM(t.total),0)>=1200 THEN 'Gold'
     WHEN COALESCE(SUM(t.total),0)>=600 THEN 'Silver' ELSE 'Bronze' END AS tier
FROM customers c LEFT JOIN order_totals t ON c.customer_id=t.customer_id AND t.status='COMPLETED'
GROUP BY c.customer_id,c.full_name ORDER BY spending DESC,c.full_name;

-- Q16: Which employees have never handled any order?
SELECT 'Q16' AS report_id, e.full_name,e.job_title FROM employees e
WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.employee_id=e.employee_id)
ORDER BY e.employee_id;

-- Q17: Which suppliers have at least one product that was never ordered?
SELECT 'Q17' AS report_id, s.supplier_name FROM suppliers s WHERE EXISTS (
    SELECT 1 FROM products p WHERE p.supplier_id=s.supplier_id
    AND NOT EXISTS (SELECT 1 FROM order_details d WHERE d.product_id=p.product_id)
) ORDER BY s.supplier_name;

-- Q18: Which completed orders are worth more than the overall average completed order?
SELECT 'Q18' AS report_id, order_id,total FROM order_totals WHERE status='COMPLETED'
AND total>(SELECT AVG(total) FROM order_totals WHERE status='COMPLETED')
ORDER BY total DESC,order_id;

-- Q19: What percentage of orders handled by each employee were cancelled?
SELECT 'Q19' AS report_id, e.full_name,COUNT(o.order_id) AS orders,
ROUND(100.0*SUM(CASE WHEN o.status='CANCELLED' THEN 1 ELSE 0 END)/COUNT(o.order_id),2) AS cancelled_pct
FROM employees e JOIN orders o ON e.employee_id=o.employee_id
GROUP BY e.employee_id,e.full_name ORDER BY cancelled_pct DESC,e.full_name;

-- Q20: Which customers completed more orders than the average customer (including zero activity)?
SELECT 'Q20' AS report_id, c.full_name,COUNT(o.order_id) AS completed_orders FROM customers c
LEFT JOIN orders o ON c.customer_id=o.customer_id AND o.status='COMPLETED'
GROUP BY c.customer_id,c.full_name
HAVING COUNT(o.order_id)>(
    SELECT AVG(order_count) FROM (
        SELECT COUNT(o2.order_id) AS order_count FROM customers c2
        LEFT JOIN orders o2 ON c2.customer_id=o2.customer_id AND o2.status='COMPLETED'
        GROUP BY c2.customer_id
    ) counts
) ORDER BY completed_orders DESC,c.full_name;

-- Q21: Which products rank first by units sold within each category?
SELECT 'Q21' AS report_id, category_name,product_name,units FROM (
    SELECT category_name,product_name,units,
        DENSE_RANK() OVER (PARTITION BY category_name ORDER BY units DESC) AS sales_rank
    FROM (
        SELECT c.category_name,p.product_name,
        SUM(CASE WHEN o.status='COMPLETED' THEN d.quantity ELSE 0 END) AS units
        FROM categories c JOIN products p ON c.category_id=p.category_id
        LEFT JOIN order_details d ON p.product_id=d.product_id
        LEFT JOIN orders o ON d.order_id=o.order_id
        GROUP BY c.category_id,c.category_name,p.product_id,p.product_name
    ) product_sales
) ranked WHERE sales_rank=1 ORDER BY category_name,product_name;

-- Q22: Which products need replenishment (stock below 15)?
SELECT 'Q22' AS report_id, product_name,stock FROM products WHERE stock<15 ORDER BY stock,product_name;

-- Q23: What is the average number of units in a completed sale?
SELECT 'Q23' AS report_id, ROUND(AVG(units),2) AS avg_units_per_order FROM (
    SELECT o.order_id,SUM(d.quantity) AS units FROM orders o
    JOIN order_details d ON o.order_id=d.order_id WHERE o.status='COMPLETED'
    GROUP BY o.order_id
) counts;

-- Q24: How much gross revenue (before order-level discounts) did each supplier's products generate?
SELECT 'Q24' AS report_id, s.supplier_name,ROUND(SUM(CASE WHEN o.status='COMPLETED' THEN d.quantity*d.unit_price ELSE 0 END),2) AS gross_revenue
FROM suppliers s LEFT JOIN products p ON s.supplier_id=p.supplier_id
LEFT JOIN order_details d ON p.product_id=d.product_id
LEFT JOIN orders o ON d.order_id=o.order_id
GROUP BY s.supplier_id,s.supplier_name ORDER BY gross_revenue DESC,s.supplier_name;

-- Q25: Which customers bought a product priced above its category average in a completed order?
SELECT 'Q25' AS report_id, c.full_name FROM customers c WHERE c.customer_id IN (
    SELECT o.customer_id FROM orders o WHERE o.status='COMPLETED' AND o.order_id IN (
        SELECT d.order_id FROM order_details d WHERE d.product_id IN (
            SELECT p.product_id FROM products p WHERE p.price > (
                SELECT AVG(x.price) FROM products x WHERE x.category_id=p.category_id
            )
        )
    )
) ORDER BY c.full_name;


-- Requirement 3: everyday operations. Run once, AFTER the report queries.
-- Each OP result grid shows real before/after values from MySQL.
USE supermarket_course_submission;

-- OP01 Register customer and profile atomically.
SET @c_before = (SELECT COUNT(*) FROM customers WHERE customer_id=101);
SET @p_before = (SELECT COUNT(*) FROM customer_profiles WHERE customer_id=101);
CALL register_customer(101,'Demo Customer','demo@example.com',NULL,'Alexandria');
SELECT 'OP01' AS evidence, @c_before AS customers_before, @p_before AS profiles_before,
       c.customer_id, c.full_name, c.email, p.phone, p.city,
       (SELECT COUNT(*) FROM customers WHERE customer_id=101) AS customers_after,
       (SELECT COUNT(*) FROM customer_profiles WHERE customer_id=101) AS profiles_after
FROM customers c JOIN customer_profiles p USING(customer_id) WHERE c.customer_id=101;

-- OP02 Add a product.
SET @prod_before = (SELECT COUNT(*) FROM products WHERE product_id=101);
INSERT INTO products VALUES(101,'Demo Tea',3,3,40,15);
SELECT 'OP02' AS evidence, @prod_before AS rows_before, p.*,
       (SELECT COUNT(*) FROM products WHERE product_id=101) AS rows_after
FROM products p WHERE product_id=101;

-- OP03 Restock a product.
SET @stock_before = (SELECT stock FROM products WHERE product_id=101);
CALL restock_product(101,10);
SELECT 'OP03' AS evidence, product_id, @stock_before AS stock_before,
       stock AS stock_after, stock-@stock_before AS stock_added
FROM products WHERE product_id=101;

-- OP04 Complete sale. Record actual inventory before and after for both products.
SET @order_before = (SELECT COUNT(*) FROM orders WHERE order_id=101);
SET @tea_before = (SELECT stock FROM products WHERE product_id=101);
SET @milk_before = (SELECT stock FROM products WHERE product_id=1);
CALL place_order(101,101,2,'2026-12-01 11:00:00',101,2,1,1,5);
SELECT 'OP04' AS evidence, @order_before AS order_rows_before, t.order_id,
       t.status, t.discount, t.total, d.product_id, d.quantity, d.unit_price,
       IF(d.product_id=101,@tea_before,@milk_before) AS stock_before,
       p.stock AS stock_after
FROM order_totals t JOIN order_details d USING(order_id)
JOIN products p USING(product_id) WHERE t.order_id=101 ORDER BY d.product_id;

-- OP05 Cancel sale and restore stock.
SET @status_before = (SELECT status FROM orders WHERE order_id=101);
SET @tea_before = (SELECT stock FROM products WHERE product_id=101);
SET @milk_before = (SELECT stock FROM products WHERE product_id=1);
CALL cancel_order(101);
SELECT 'OP05' AS evidence, t.order_id, @status_before AS status_before,
       t.status AS status_after, d.product_id, d.quantity AS returned_qty,
       IF(d.product_id=101,@tea_before,@milk_before) AS stock_before,
       p.stock AS stock_after, t.total AS original_total
FROM order_totals t JOIN order_details d USING(order_id)
JOIN products p USING(product_id) WHERE t.order_id=101 ORDER BY d.product_id;

-- OP06 Increase prices by 5% based on aggregated completed sales (>=10 units).
DROP TEMPORARY TABLE IF EXISTS price_before;
CREATE TEMPORARY TABLE price_before AS
SELECT p.product_id,p.product_name,p.price,SUM(d.quantity) AS units
FROM products p JOIN order_details d ON d.product_id=p.product_id
JOIN orders o ON o.order_id=d.order_id WHERE o.status='COMPLETED'
GROUP BY p.product_id,p.product_name,p.price HAVING SUM(d.quantity)>=10;
CALL raise_popular_prices(10);
SELECT 'OP06' AS evidence,b.product_id,b.product_name,b.units,
       b.price AS price_before,p.price AS price_after
FROM price_before b JOIN products p USING(product_id) ORDER BY b.product_id;
DROP TEMPORARY TABLE price_before;

-- OP07 Full rollback: second product is out of stock, first line must also be undone.
DELIMITER $$
CREATE PROCEDURE demonstrate_full_rollback()
BEGIN
    DECLARE v_error TEXT DEFAULT NULL;
    DECLARE v_before INT;
    DECLARE v_second_before INT;
    DECLARE v_orders_before INT;
    DECLARE v_lines_before INT;
    SELECT stock INTO v_before FROM products WHERE product_id=101;
    SELECT stock INTO v_second_before FROM products WHERE product_id=14;
    SELECT COUNT(*) INTO v_orders_before FROM orders WHERE order_id=102;
    SELECT COUNT(*) INTO v_lines_before FROM order_details WHERE order_id=102;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_error=MESSAGE_TEXT;
        END;
        CALL place_order(102,101,2,'2026-12-01 11:30:00',101,2,14,999999,0);
    END;
    SELECT 'OP07' AS evidence, v_before AS stock_before,
        (SELECT stock FROM products WHERE product_id=101) AS stock_after,
        v_second_before AS second_stock_before,
        (SELECT stock FROM products WHERE product_id=14) AS second_stock_after,
        v_orders_before AS orders_before,
        (SELECT COUNT(*) FROM orders WHERE order_id=102) AS orders_after,
        v_lines_before AS lines_before,
        (SELECT COUNT(*) FROM order_details WHERE order_id=102) AS lines_after,
        v_error AS actual_mysql_error,
        IF(v_error IS NOT NULL AND v_before=(SELECT stock FROM products WHERE product_id=101)
          AND v_second_before=(SELECT stock FROM products WHERE product_id=14)
          AND NOT EXISTS(SELECT 1 FROM orders WHERE order_id=102)
          AND NOT EXISTS(SELECT 1 FROM order_details WHERE order_id=102),'PASS','FAIL') AS result;
END$$
DELIMITER ;
CALL demonstrate_full_rollback();
DROP PROCEDURE demonstrate_full_rollback;

-- OP08 Partial rollback: invalid optional discount; retain valid sale.
SET @order_before = (SELECT COUNT(*) FROM orders WHERE order_id=103);
SET @stock_before = (SELECT stock FROM products WHERE product_id=101);
CALL place_order(103,101,2,'2026-12-01 12:00:00',101,2,NULL,NULL,150);
SELECT 'OP08' AS evidence, @order_before AS orders_before,t.order_id,
       150 AS attempted_discount,t.discount AS saved_discount,t.status,t.total,
       d.quantity,@stock_before AS stock_before,p.stock AS stock_after,
       IF(t.status='COMPLETED' AND t.discount=0 AND p.stock=@stock_before-d.quantity,
          'PASS','FAIL') AS result
FROM order_totals t JOIN order_details d USING(order_id)
JOIN products p USING(product_id) WHERE t.order_id=103;

-- Requirement 3: referential actions. Temporary demonstrations are rolled back.
-- FK01 ON UPDATE CASCADE and ON DELETE CASCADE.
START TRANSACTION;
INSERT INTO customers VALUES(201,'Temporary Customer','temporary@example.com');
INSERT INTO customer_profiles VALUES(201,NULL,'Cairo');
SET @child_before = (SELECT customer_id FROM customer_profiles WHERE customer_id=201);
UPDATE customers SET customer_id=202 WHERE customer_id=201;
SET @child_after = (SELECT customer_id FROM customer_profiles WHERE customer_id=202);
DELETE FROM customers WHERE customer_id=202;
SELECT 'FK01' AS evidence,@child_before AS child_key_before,@child_after AS child_key_after_update,
       (SELECT COUNT(*) FROM customer_profiles WHERE customer_id IN (201,202)) AS children_after_delete,
       IF(@child_before=201 AND @child_after=202 AND NOT EXISTS
          (SELECT 1 FROM customer_profiles WHERE customer_id IN (201,202)),'PASS','FAIL') AS result;
ROLLBACK;

-- FK02 ON DELETE SET NULL and ON UPDATE RESTRICT on the recursive FK.
DELIMITER $$
CREATE PROCEDURE demonstrate_manager_fk()
BEGIN
    DECLARE v_error TEXT DEFAULT NULL;
    DECLARE v_before INT;
    START TRANSACTION;
    INSERT INTO employees VALUES(201,'Temporary Manager','Manager',NULL,1);
    INSERT INTO employees VALUES(202,'Temporary Cashier','Cashier',201,1);
    SELECT manager_id INTO v_before FROM employees WHERE employee_id=202;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_error=MESSAGE_TEXT;
        END;
        UPDATE employees SET employee_id=203 WHERE employee_id=201;
    END;
    SELECT 'FK02A' AS evidence,v_before AS manager_before,manager_id AS manager_after_update,
           v_error AS actual_mysql_error,
           IF(v_error IS NOT NULL AND manager_id=v_before,'PASS','FAIL') AS result
    FROM employees WHERE employee_id=202;
    DELETE FROM employees WHERE employee_id=201;
    SELECT 'FK02B' AS evidence,employee_id,v_before AS manager_before_delete,
           manager_id AS manager_after_delete,
           IF(manager_id IS NULL,'PASS','FAIL') AS result
    FROM employees WHERE employee_id=202;
    ROLLBACK;
END$$
DELIMITER ;
CALL demonstrate_manager_fk();
DROP PROCEDURE demonstrate_manager_fk;

-- FK03 ON DELETE RESTRICT.
DELIMITER $$
CREATE PROCEDURE demonstrate_restrict()
BEGIN
    DECLARE v_error TEXT DEFAULT NULL;
    DECLARE v_parent_before INT;
    DECLARE v_children_before INT;
    START TRANSACTION;
    SELECT COUNT(*) INTO v_parent_before FROM categories WHERE category_id=1;
    SELECT COUNT(*) INTO v_children_before FROM products WHERE category_id=1;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_error=MESSAGE_TEXT;
        END;
        DELETE FROM categories WHERE category_id=1;
    END;
    SELECT 'FK03' AS evidence,v_parent_before AS parent_before,
           (SELECT COUNT(*) FROM categories WHERE category_id=1) AS parent_after,
           v_children_before AS children_before,
           (SELECT COUNT(*) FROM products WHERE category_id=1) AS children_after,
           v_error AS actual_mysql_error,
           IF(v_error IS NOT NULL AND v_parent_before=(SELECT COUNT(*) FROM categories WHERE category_id=1)
               AND v_children_before=(SELECT COUNT(*) FROM products WHERE category_id=1),'PASS','FAIL') AS result;
    ROLLBACK;
END$$
DELIMITER ;
CALL demonstrate_restrict();
DROP PROCEDURE demonstrate_restrict;
