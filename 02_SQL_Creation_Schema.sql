-- SQL Creation Schema | Requirements 1 and 2 | MySQL 8.0.16+ / InnoDB
-- Run this file ONCE, on a new schema. It never deletes an existing database.
-- A separate schema name protects the earlier supermarket_course database.
-- Execute in MySQL Workbench with Ctrl+Shift+Enter (entire script).
-- Save the sample row-count and integrity-results grids.
SET SESSION foreign_key_checks = 1;
SET SESSION sql_mode = 'ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ENGINE_SUBSTITUTION';

-- =====================================================================
-- 01_schema.sql
-- Run once on a clean MySQL 8.0.16+ server.
-- This deliberately does not drop an existing database.
CREATE DATABASE supermarket_course_submission CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE supermarket_course_submission;

CREATE TABLE customers (
    customer_id INT PRIMARY KEY,
    full_name VARCHAR(80) NOT NULL,
    email VARCHAR(120) NOT NULL UNIQUE
) ENGINE=InnoDB;

CREATE TABLE customer_profiles (
    customer_id INT PRIMARY KEY,
    phone VARCHAR(20) UNIQUE,
    city VARCHAR(50) NOT NULL,
    FOREIGN KEY (customer_id) REFERENCES customers(customer_id)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

CREATE TABLE employees (
    employee_id INT PRIMARY KEY,
    full_name VARCHAR(80) NOT NULL,
    job_title ENUM('Manager','Cashier','Stock Clerk') NOT NULL,
    manager_id INT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    CHECK (active IN (0,1)),
    FOREIGN KEY (manager_id) REFERENCES employees(employee_id)
        ON DELETE SET NULL ON UPDATE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE categories (
    category_id INT PRIMARY KEY,
    category_name VARCHAR(60) NOT NULL UNIQUE
) ENGINE=InnoDB;

CREATE TABLE suppliers (
    supplier_id INT PRIMARY KEY,
    supplier_name VARCHAR(80) NOT NULL UNIQUE,
    phone VARCHAR(20)
) ENGINE=InnoDB;

CREATE TABLE products (
    product_id INT PRIMARY KEY,
    product_name VARCHAR(80) NOT NULL UNIQUE,
    category_id INT NOT NULL,
    supplier_id INT NOT NULL,
    price DECIMAL(10,2) NOT NULL CHECK (price > 0),
    stock INT NOT NULL CHECK (stock >= 0),
    FOREIGN KEY (category_id) REFERENCES categories(category_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    FOREIGN KEY (supplier_id) REFERENCES suppliers(supplier_id)
        ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

CREATE TABLE orders (
    order_id INT PRIMARY KEY,
    customer_id INT NOT NULL,
    employee_id INT NOT NULL,
    order_date DATETIME NOT NULL,
    status ENUM('OPEN','COMPLETED','CANCELLED') NOT NULL DEFAULT 'OPEN',
    discount DECIMAL(5,2) NOT NULL DEFAULT 0 CHECK (discount BETWEEN 0 AND 100),
    FOREIGN KEY (customer_id) REFERENCES customers(customer_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    FOREIGN KEY (employee_id) REFERENCES employees(employee_id)
        ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB;

CREATE TABLE order_details (
    order_id INT NOT NULL,
    product_id INT NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    unit_price DECIMAL(10,2) NOT NULL CHECK (unit_price > 0),
    PRIMARY KEY (order_id, product_id),
    FOREIGN KEY (order_id) REFERENCES orders(order_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    FOREIGN KEY (product_id) REFERENCES products(product_id)
        ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- Historical price is a fact about the sale, not a duplicate of today's price.
-- The total is derived, never stored twice. Cancelled orders remain visible.
CREATE VIEW order_totals AS
SELECT o.order_id, o.customer_id, o.employee_id, o.order_date, o.status,
       o.discount, COALESCE(SUM(d.quantity*d.unit_price),0) AS subtotal,
       ROUND(COALESCE(SUM(d.quantity*d.unit_price),0)*(100-o.discount)/100,2) AS total
FROM orders o LEFT JOIN order_details d ON d.order_id=o.order_id
GROUP BY o.order_id,o.customer_id,o.employee_id,o.order_date,o.status,o.discount;

-- =====================================================================
-- 02_rules_operations.sql
USE supermarket_course_submission;
DELIMITER $$

-- Reject self-management on direct inserts and updates.
CREATE TRIGGER employees_bi BEFORE INSERT ON employees FOR EACH ROW
BEGIN
    IF NEW.employee_id = NEW.manager_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Employee cannot manage himself';
    END IF;
END$$
CREATE TRIGGER employees_bu BEFORE UPDATE ON employees FOR EACH ROW
BEGIN
    IF NEW.employee_id = NEW.manager_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Employee cannot manage himself';
    END IF;
END$$

-- Cross-table check on direct order inserts.
CREATE TRIGGER orders_bi BEFORE INSERT ON orders FOR EACH ROW
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM employees
        WHERE employee_id=NEW.employee_id AND active=1 AND job_title IN ('Cashier','Manager')
    ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='An active cashier or manager is required';
    END IF;
END$$

-- Cross-table check on line inserts; lines belong to open orders only.
CREATE TRIGGER details_bi BEFORE INSERT ON order_details FOR EACH ROW
BEGIN
    IF NOT EXISTS (SELECT 1 FROM orders WHERE order_id=NEW.order_id AND status='OPEN') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Order must be open';
    END IF;
END$$

CREATE PROCEDURE register_customer(
    IN p_id INT, IN p_name VARCHAR(80), IN p_email VARCHAR(120),
    IN p_phone VARCHAR(20), IN p_city VARCHAR(50))
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    INSERT INTO customers VALUES(p_id,p_name,p_email);
    INSERT INTO customer_profiles VALUES(p_id,p_phone,p_city);
    COMMIT;
END$$

-- Internal helper. Call only inside place_order's transaction.
CREATE PROCEDURE add_sale_line(IN p_order INT, IN p_product INT, IN p_qty INT)
BEGIN
    DECLARE v_price DECIMAL(10,2);
    IF p_qty IS NULL OR p_qty <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Quantity must be positive';
    END IF;
    -- Atomic guarded update also locks the product until commit/rollback.
    UPDATE products SET stock=stock-p_qty
    WHERE product_id=p_product AND stock>=p_qty;
    IF ROW_COUNT() <> 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Product missing or insufficient stock';
    END IF;
    SELECT price INTO v_price FROM products WHERE product_id=p_product;
    INSERT INTO order_details VALUES(p_order,p_product,p_qty,v_price);
END$$

-- A sale has one or two distinct products in this course demo.
-- NULL second product means one item. A rejected optional discount preserves the sale.
CREATE PROCEDURE place_order(
    IN p_order INT, IN p_customer INT, IN p_employee INT, IN p_date DATETIME,
    IN p_product1 INT, IN p_qty1 INT, IN p_product2 INT, IN p_qty2 INT,
    IN p_discount DECIMAL(5,2))
BEGIN
    DECLARE v_discount_failed BOOLEAN DEFAULT FALSE;
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT job_title INTO v_role FROM employees
    WHERE employee_id=p_employee AND active=1 FOR UPDATE;
    IF v_role IS NULL OR v_role NOT IN ('Cashier','Manager') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='An active cashier or manager is required';
    END IF;
    IF p_product2 IS NOT NULL AND p_product1=p_product2 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Use distinct products in a sale';
    END IF;
    INSERT INTO orders(order_id,customer_id,employee_id,order_date)
    VALUES(p_order,p_customer,p_employee,p_date);
    CALL add_sale_line(p_order,p_product1,p_qty1);
    IF p_product2 IS NOT NULL THEN
        CALL add_sale_line(p_order,p_product2,p_qty2);
    END IF;

    SAVEPOINT before_discount;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION SET v_discount_failed=TRUE;
        IF p_discount IS NOT NULL THEN
            UPDATE orders SET discount=p_discount WHERE order_id=p_order;
        END IF;
    END;
    IF v_discount_failed THEN
        ROLLBACK TO SAVEPOINT before_discount;
    END IF;
    RELEASE SAVEPOINT before_discount;
    UPDATE orders SET status='COMPLETED' WHERE order_id=p_order;
    COMMIT;
    SELECT p_order AS order_id,
           IF(v_discount_failed,'Discount rejected; sale committed','Sale committed') AS outcome;
END$$

CREATE PROCEDURE cancel_order(IN p_order INT)
BEGIN
    DECLARE v_status VARCHAR(20) DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT status INTO v_status FROM orders WHERE order_id=p_order FOR UPDATE;
    IF v_status IS NULL OR v_status <> 'COMPLETED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Only completed sales can be cancelled';
    END IF;
    UPDATE products p JOIN order_details d ON p.product_id=d.product_id
    SET p.stock=p.stock+d.quantity WHERE d.order_id=p_order;
    UPDATE orders SET status='CANCELLED' WHERE order_id=p_order;
    COMMIT;
END$$

CREATE PROCEDURE restock_product(IN p_product INT, IN p_qty INT)
BEGIN
    IF p_qty IS NULL OR p_qty<=0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Restock quantity must be positive';
    END IF;
    UPDATE products SET stock=stock+p_qty WHERE product_id=p_product;
    IF ROW_COUNT()<>1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Product not found';
    END IF;
END$$

CREATE PROCEDURE raise_popular_prices(IN p_min_units INT)
BEGIN
    IF p_min_units IS NULL OR p_min_units<=0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Minimum units must be positive';
    END IF;
    -- This query modifies products based on aggregated sales in other tables.
    UPDATE products p JOIN (
        SELECT d.product_id, SUM(d.quantity) AS units
        FROM order_details d JOIN orders o ON o.order_id=d.order_id
        WHERE o.status='COMPLETED'
        GROUP BY d.product_id HAVING SUM(d.quantity)>=p_min_units
    ) s ON p.product_id=s.product_id
    SET p.price=ROUND(p.price*1.05,2);
END$$
DELIMITER ;

-- =====================================================================
-- 03_sample_data.sql
USE supermarket_course_submission;
-- Fictional sample data. Stock begins at opening quantities.
INSERT INTO customers VALUES
(1, 'Ahmed Ali', 'customer01@example.com'),
(2, 'Mariam Hassan', 'customer02@example.com'),
(3, 'Omar Salem', 'customer03@example.com'),
(4, 'Nour Adel', 'customer04@example.com'),
(5, 'Youssef Khaled', 'customer05@example.com'),
(6, 'Salma Tarek', 'customer06@example.com'),
(7, 'Hana Samir', 'customer07@example.com'),
(8, 'Karim Amin', 'customer08@example.com'),
(9, 'Farah Nabil', 'customer09@example.com'),
(10, 'Mostafa Said', 'customer10@example.com'),
(11, 'Malak Ashraf', 'customer11@example.com'),
(12, 'Ali Fathy', 'customer12@example.com');

INSERT INTO customer_profiles VALUES
(1, '01000000001', 'Cairo'),
(2, '01000000002', 'Giza'),
(3, '01000000003', 'Alexandria'),
(4, NULL, 'Cairo'),
(5, '01000000005', 'Giza'),
(6, '01000000006', 'Alexandria'),
(7, '01000000007', 'Cairo'),
(8, NULL, 'Giza'),
(9, '01000000009', 'Alexandria'),
(10, '01000000010', 'Cairo'),
(11, '01000000011', 'Giza'),
(12, NULL, 'Alexandria');

INSERT INTO employees VALUES
(1, 'Amr Mahmoud', 'Manager', NULL, 1);

INSERT INTO employees VALUES
(2, 'Heba Said', 'Cashier', 1, 1),
(3, 'Hassan Omar', 'Cashier', 1, 1),
(4, 'Aya Ali', 'Cashier', 1, 1),
(5, 'Tamer Adel', 'Cashier', 1, 1),
(6, 'Nada Kamal', 'Cashier', 1, 1),
(7, 'Mohamed Samy', 'Cashier', 1, 1),
(8, 'Laila Amin', 'Stock Clerk', 1, 1),
(9, 'Sami Nasser', 'Stock Clerk', 1, 1),
(10, 'Rana Hany', 'Cashier', 1, 0);

INSERT INTO categories VALUES
(1, 'Dairy'),
(2, 'Bakery'),
(3, 'Beverages'),
(4, 'Grains'),
(5, 'Snacks'),
(6, 'Produce'),
(7, 'Frozen'),
(8, 'Cleaning'),
(9, 'Personal Care'),
(10, 'Household');

INSERT INTO suppliers VALUES
(1, 'Delta Dairy', '01200000001'),
(2, 'City Bakery', '01200000002'),
(3, 'Nile Drinks', NULL),
(4, 'Harvest Foods', '01200000004'),
(5, 'Snack House', '01200000005'),
(6, 'Green Farm', NULL),
(7, 'Ice Market', '01200000007'),
(8, 'Clean Home', '01200000008'),
(9, 'Care Plus', NULL),
(10, 'Home Supply', '01200000010');

INSERT INTO products VALUES
(1, 'Milk 1L', 1, 1, 45, 133),
(2, 'Yogurt 500g', 1, 1, 30, 136),
(3, 'Bread Loaf', 2, 2, 20, 139),
(4, 'Croissant Pack', 2, 2, 55, 142),
(5, 'Orange Juice', 3, 3, 40, 145),
(6, 'Water 1.5L', 3, 3, 12, 148),
(7, 'Rice 1kg', 4, 4, 38, 151),
(8, 'Pasta 500g', 4, 4, 24, 154),
(9, 'Potato Chips', 5, 5, 15, 157),
(10, 'Chocolate Bar', 5, 5, 25, 160),
(11, 'Apples 1kg', 6, 6, 60, 163),
(12, 'Tomatoes 1kg', 6, 6, 22, 166),
(13, 'Frozen Peas', 7, 7, 52, 169),
(14, 'Frozen Chicken', 7, 7, 180, 8),
(15, 'Dish Soap', 8, 8, 65, 175),
(16, 'Laundry Powder', 8, 8, 120, 178),
(17, 'Shampoo', 9, 9, 95, 181),
(18, 'Toothpaste', 9, 9, 48, 184),
(19, 'Paper Towels', 10, 10, 50, 187),
(20, 'Storage Bags', 10, 10, 35, 190),
(21, 'Cheese 250g', 1, 1, 75, 193),
(22, 'Napkins', 10, 10, 18, 196);

-- 48 historical sales, two line items each, across August-November.
CALL place_order(1, 1, 1, '2026-08-01 10:01:00', 4, 3, 1, 2, 5);
CALL place_order(2, 2, 2, '2026-08-03 10:02:00', 8, 1, 5, 1, 10);
CALL place_order(3, 3, 3, '2026-08-05 10:03:00', 20, 1, 15, 1, 0);
CALL place_order(4, 4, 4, '2026-08-07 10:04:00', 3, 2, 7, 1, 0);
CALL place_order(5, 5, 5, '2026-08-09 10:05:00', 19, 5, 7, 4, 5);
CALL place_order(6, 6, 6, '2026-08-11 10:06:00', 8, 5, 16, 3, 10);
CALL place_order(7, 7, 7, '2026-08-13 10:07:00', 1, 4, 6, 3, 0);
CALL place_order(8, 8, 1, '2026-08-15 10:08:00', 9, 2, 5, 3, 0);
CALL place_order(9, 9, 2, '2026-08-17 10:09:00', 4, 4, 3, 1, 5);
CALL place_order(10, 10, 3, '2026-08-19 10:10:00', 12, 5, 20, 3, 10);
CALL place_order(11, 1, 4, '2026-08-21 10:11:00', 2, 5, 16, 1, 0);
CALL place_order(12, 2, 5, '2026-08-23 10:12:00', 13, 5, 3, 3, 0);
CALL place_order(13, 3, 6, '2026-09-01 10:13:00', 12, 1, 7, 1, 5);
CALL place_order(14, 4, 7, '2026-09-03 10:14:00', 8, 1, 10, 2, 10);
CALL place_order(15, 5, 1, '2026-09-05 10:15:00', 4, 3, 13, 4, 0);
CALL place_order(16, 6, 2, '2026-09-07 10:16:00', 12, 3, 6, 3, 0);
CALL place_order(17, 7, 3, '2026-09-09 10:17:00', 7, 1, 9, 2, 5);
CALL place_order(18, 8, 4, '2026-09-11 10:18:00', 19, 2, 8, 4, 10);
CALL place_order(19, 9, 5, '2026-09-13 10:19:00', 13, 5, 9, 2, 0);
CALL place_order(20, 10, 6, '2026-09-15 10:20:00', 11, 2, 2, 1, 0);
CALL place_order(21, 1, 7, '2026-09-17 10:21:00', 11, 3, 13, 1, 5);
CALL place_order(22, 2, 1, '2026-09-19 10:22:00', 7, 2, 11, 4, 10);
CALL place_order(23, 3, 2, '2026-09-21 10:23:00', 13, 2, 16, 3, 0);
CALL place_order(24, 4, 3, '2026-09-23 10:24:00', 5, 5, 8, 3, 0);
CALL place_order(25, 5, 4, '2026-10-01 10:25:00', 20, 5, 15, 4, 5);
CALL place_order(26, 6, 5, '2026-10-03 10:26:00', 12, 2, 8, 4, 10);
CALL place_order(27, 7, 6, '2026-10-05 10:27:00', 3, 1, 2, 2, 0);
CALL place_order(28, 8, 7, '2026-10-07 10:28:00', 6, 5, 15, 1, 0);
CALL place_order(29, 9, 1, '2026-10-09 10:29:00', 13, 5, 20, 4, 5);
CALL place_order(30, 10, 2, '2026-10-11 10:30:00', 18, 5, 9, 1, 10);
CALL place_order(31, 1, 3, '2026-10-13 10:31:00', 4, 3, 19, 3, 0);
CALL place_order(32, 2, 4, '2026-10-15 10:32:00', 4, 4, 10, 2, 0);
CALL place_order(33, 3, 5, '2026-10-17 10:33:00', 16, 3, 1, 2, 5);
CALL place_order(34, 4, 6, '2026-10-19 10:34:00', 18, 3, 4, 2, 10);
CALL place_order(35, 5, 7, '2026-10-21 10:35:00', 5, 2, 12, 1, 0);
CALL place_order(36, 6, 1, '2026-10-23 10:36:00', 11, 1, 17, 1, 0);
CALL place_order(37, 7, 2, '2026-11-01 10:37:00', 12, 2, 10, 1, 5);
CALL place_order(38, 8, 3, '2026-11-03 10:38:00', 8, 1, 3, 4, 10);
CALL place_order(39, 9, 4, '2026-11-05 10:39:00', 3, 2, 19, 2, 0);
CALL place_order(40, 10, 5, '2026-11-07 10:40:00', 17, 2, 19, 3, 0);
CALL place_order(41, 1, 6, '2026-11-09 10:41:00', 18, 2, 15, 2, 5);
CALL place_order(42, 2, 7, '2026-11-11 10:42:00', 10, 3, 13, 4, 10);
CALL place_order(43, 3, 1, '2026-11-13 10:43:00', 18, 1, 16, 2, 0);
CALL place_order(44, 4, 2, '2026-11-15 10:44:00', 8, 3, 3, 1, 0);
CALL place_order(45, 5, 3, '2026-11-17 10:45:00', 20, 2, 19, 2, 5);
CALL place_order(46, 6, 4, '2026-11-19 10:46:00', 1, 1, 3, 2, 10);
CALL place_order(47, 7, 5, '2026-11-21 10:47:00', 3, 3, 2, 1, 0);
CALL place_order(48, 8, 6, '2026-11-23 10:48:00', 18, 3, 8, 4, 0);
-- Cancel two historical orders and return their inventory.
CALL cancel_order(7);
CALL cancel_order(29);

SELECT 
 (SELECT COUNT(*) FROM customers) AS customers,
 (SELECT COUNT(*) FROM customer_profiles) AS profiles,
 (SELECT COUNT(*) FROM employees) AS employees,
 (SELECT COUNT(*) FROM categories) AS categories,
 (SELECT COUNT(*) FROM suppliers) AS suppliers,
 (SELECT COUNT(*) FROM products) AS products,
 (SELECT COUNT(*) FROM orders) AS orders,
 (SELECT COUNT(*) FROM order_details) AS total_lines;

-- =====================================================================
-- 05_integrity_tests.sql
USE supermarket_course_submission;
-- Each invalid statement is attempted in a transaction and always rolled back.
-- The handler captures the actual server error instead of stopping the script.
DROP TEMPORARY TABLE IF EXISTS integrity_results;
CREATE TEMPORARY TABLE integrity_results (test_id INT PRIMARY KEY, result VARCHAR(40), mysql_errno INT, actual_mysql_error TEXT) ENGINE=InnoDB;
DELIMITER $$
CREATE PROCEDURE test_invalid_data(IN p_test INT)
BEGIN
    DECLARE v_error TEXT DEFAULT NULL;
    DECLARE v_errno INT DEFAULT NULL;
    START TRANSACTION;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_errno = MYSQL_ERRNO, v_error = MESSAGE_TEXT;
        END;
        CASE p_test
            WHEN 1 THEN INSERT INTO customers VALUES(900,'Duplicate','customer01@example.com');
            WHEN 2 THEN UPDATE products SET stock=-1 WHERE product_id=1;
            WHEN 3 THEN INSERT INTO products VALUES(900,'Bad category',999,1,10,10);
            WHEN 4 THEN INSERT INTO orders(order_id,customer_id,employee_id,order_date)
                        VALUES(900,1,10,'2026-12-01 10:00:00');
            WHEN 5 THEN INSERT INTO order_details VALUES(1,21,1,75);
            WHEN 6 THEN UPDATE employees SET manager_id=2 WHERE employee_id=2;
        END CASE;
    END;
    ROLLBACK;
    INSERT INTO integrity_results VALUES (p_test, IF(v_error IS NULL,'FAIL: statement accepted','PASS: rejected'), v_errno, v_error);
END$$
DELIMITER ;
-- T1 duplicate email; T2 negative stock; T3 missing category FK.
-- T4 inactive cashier (employees/orders); T5 completed order (orders/details).
-- T6 self-management.
CALL test_invalid_data(1);
CALL test_invalid_data(2);
CALL test_invalid_data(3);
CALL test_invalid_data(4);
CALL test_invalid_data(5);
CALL test_invalid_data(6);
DROP PROCEDURE test_invalid_data;


-- SCREENSHOT T01-T06: actual server error codes and messages.
SELECT * FROM integrity_results ORDER BY test_id;
DROP TEMPORARY TABLE integrity_results;
