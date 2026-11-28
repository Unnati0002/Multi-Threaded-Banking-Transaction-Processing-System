DROP VIEW  IF EXISTS v_reconciliation_breaks;
DROP TABLE IF EXISTS failed_transaction, transaction_audit, bank_transaction, account, customer CASCADE;
DROP FUNCTION IF EXISTS forbid_modification();

CREATE TABLE customer (
    customer_id  BIGSERIAL    PRIMARY KEY,
    full_name    VARCHAR(100) NOT NULL,
    email        VARCHAR(100) UNIQUE,
    phone        VARCHAR(20),
    created_at   TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE TABLE account (
    account_id   BIGSERIAL     PRIMARY KEY,
    account_no   VARCHAR(20)   NOT NULL UNIQUE,
    customer_id  BIGINT        NOT NULL REFERENCES customer(customer_id),
    balance      NUMERIC(15,2) NOT NULL DEFAULT 0 CHECK (balance >= 0),
    status       VARCHAR(10)   NOT NULL DEFAULT 'ACTIVE'
                 CHECK (status IN ('ACTIVE','INACTIVE','FROZEN','CLOSED')),
    version      BIGINT        NOT NULL DEFAULT 0,
    created_at   TIMESTAMPTZ   NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE TABLE bank_transaction (
    transaction_id          VARCHAR(40)   PRIMARY KEY,
    channel                 VARCHAR(10),
    txn_type                VARCHAR(10),
    source_account_no       VARCHAR(20),
    destination_account_no  VARCHAR(20),
    source_account_id       BIGINT REFERENCES account(account_id),
    destination_account_id  BIGINT REFERENCES account(account_id),
    amount                  NUMERIC(19,4),
    status                  VARCHAR(10)   NOT NULL DEFAULT 'RECEIVED'
                            CHECK (status IN ('RECEIVED','SUCCESS','REJECTED','FAILED')),
    reason_code             VARCHAR(30),
    reason_text             VARCHAR(200),
    attempt_count           INT           NOT NULL DEFAULT 1,
    created_at              TIMESTAMPTZ   NOT NULL DEFAULT now(),
    processed_at            TIMESTAMPTZ,
    CONSTRAINT chk_reason_required CHECK (status NOT IN ('REJECTED','FAILED') OR reason_code IS NOT NULL)
);

CREATE TABLE transaction_audit (
    audit_id        BIGSERIAL     PRIMARY KEY,
    transaction_id  VARCHAR(40)   NOT NULL REFERENCES bank_transaction(transaction_id),
    event_type      VARCHAR(25)   NOT NULL
                    CHECK (event_type IN ('RECEIVED','DEBITED','CREDITED','SUCCESS','REJECTED',
                                          'DUPLICATE_IGNORED','KEY_CONFLICT','FAILED')),
    account_id      BIGINT        REFERENCES account(account_id),
    amount_delta    NUMERIC(15,2),
    balance_after   NUMERIC(15,2),
    thread_name     VARCHAR(100),
    duration_ms     INT           CHECK (duration_ms IS NULL OR duration_ms >= 0),
    details         VARCHAR(500),
    created_at      TIMESTAMPTZ   NOT NULL DEFAULT now(),
    CONSTRAINT chk_movement CHECK ((event_type IN ('DEBITED','CREDITED')) = (amount_delta IS NOT NULL))
);

CREATE TABLE failed_transaction (
    failure_id      BIGSERIAL     PRIMARY KEY,
    transaction_id  VARCHAR(40)   NOT NULL REFERENCES bank_transaction(transaction_id),
    error_category  VARCHAR(15)   NOT NULL DEFAULT 'TECHNICAL'
                    CHECK (error_category IN ('VALIDATION','BUSINESS_RULE','DUPLICATE','TECHNICAL')),
    reason          VARCHAR(500)  NOT NULL,
    sql_state       VARCHAR(10),
    request_payload VARCHAR(500),
    attempts        INT           CHECK (attempts IS NULL OR attempts >= 1),
    resolved        BOOLEAN       NOT NULL DEFAULT FALSE,
    failed_at       TIMESTAMPTZ   NOT NULL DEFAULT now()
);

CREATE INDEX idx_account_customer     ON account(customer_id);
CREATE INDEX idx_txn_source_account   ON bank_transaction(source_account_id);
CREATE INDEX idx_txn_dest_account     ON bank_transaction(destination_account_id);
CREATE INDEX idx_audit_transaction    ON transaction_audit(transaction_id);
CREATE INDEX idx_audit_account        ON transaction_audit(account_id);
CREATE INDEX idx_failed_transaction   ON failed_transaction(transaction_id);

CREATE FUNCTION forbid_modification() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION '% is append-only', TG_TABLE_NAME;
END; $$ LANGUAGE plpgsql;

CREATE TRIGGER trg_audit_immutable BEFORE UPDATE OR DELETE ON transaction_audit
    FOR EACH ROW EXECUTE FUNCTION forbid_modification();

CREATE VIEW v_reconciliation_breaks AS
SELECT a.account_id, a.account_no, a.balance AS account_balance,
       COALESCE(SUM(t.amount_delta), 0) AS audited_balance
FROM account a LEFT JOIN transaction_audit t ON t.account_id = a.account_id
GROUP BY a.account_id, a.account_no, a.balance
HAVING a.balance <> COALESCE(SUM(t.amount_delta), 0);