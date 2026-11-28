INSERT INTO customer(full_name, email, phone) VALUES
  ('Asha Verma',  'asha@example.com',  '9000000001'),
  ('Ravi Singh',  'ravi@example.com',  '9000000002'),
  ('Meera Iyer',  'meera@example.com', '9000000003');

INSERT INTO account(account_no, customer_id, status)
SELECT v.account_no, c.customer_id, v.status
FROM (VALUES ('ACC1001','asha@example.com','ACTIVE'),
             ('ACC1002','asha@example.com','ACTIVE'),
             ('ACC2004','ravi@example.com','ACTIVE'),
             ('ACC2005','ravi@example.com','ACTIVE'),
             ('ACC3001','meera@example.com','INACTIVE'),
             ('ACC3002','meera@example.com','FROZEN')) AS v(account_no, email, status)
JOIN customer c ON c.email = v.email;

CREATE TEMP TABLE opening(account_no VARCHAR(20), amount NUMERIC(15,2));
INSERT INTO opening VALUES ('ACC1001',50000),('ACC1002',10000),('ACC2004',25000),('ACC2005',5000),
                           ('ACC3001',1000),('ACC3002',2000);

INSERT INTO bank_transaction(transaction_id, channel, txn_type, destination_account_no, destination_account_id,
                             amount, status, processed_at)
SELECT 'SEED-' || o.account_no, 'BRANCH', 'DEPOSIT', o.account_no, a.account_id, o.amount, 'SUCCESS', now()
FROM opening o JOIN account a USING (account_no);

UPDATE account a SET balance = o.amount FROM opening o WHERE a.account_no = o.account_no;

INSERT INTO transaction_audit(transaction_id, event_type, account_id, amount_delta, balance_after, thread_name, details)
SELECT 'SEED-' || o.account_no, 'CREDITED', a.account_id, o.amount, o.amount, 'seed-script', 'opening balance'
FROM opening o JOIN account a USING (account_no);

DROP TABLE opening;