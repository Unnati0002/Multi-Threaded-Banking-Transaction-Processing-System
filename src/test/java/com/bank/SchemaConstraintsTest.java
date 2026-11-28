package com.bank;

import org.junit.jupiter.api.*;

import java.sql.*;

import static org.junit.jupiter.api.Assertions.*;

class SchemaConstraintsTest {
    private Connection c;

    @BeforeEach void open() throws SQLException { c = Db.open(); c.setAutoCommit(false); }
    @AfterEach  void close() throws SQLException { c.rollback(); c.close(); }

    private String sqlStateOf(String sql) throws SQLException {
        try (Statement st = c.createStatement()) {
            st.execute(sql);
        } catch (SQLException e) {
            c.rollback();
            return e.getSQLState();
        }
        return "NO_ERROR";
    }

    private long count(String sql) throws SQLException {
        try (Statement st = c.createStatement(); ResultSet rs = st.executeQuery(sql)) { rs.next(); return rs.getLong(1); }
    }

    @Test void connects() throws SQLException {
        assertEquals(1, count("SELECT 1"));
    }

    @Test void allFiveTablesExist() throws SQLException {
        assertEquals(5, count("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='public' AND table_name IN " +
                "('customer','account','bank_transaction','transaction_audit','failed_transaction')"));
    }

    @Test void seedDataLoaded() throws SQLException {
        assertEquals(3, count("SELECT COUNT(*) FROM customer"));
        assertEquals(6, count("SELECT COUNT(*) FROM account"));
    }

    @Test void negativeBalanceIsRejectedByDatabase() throws SQLException {
        assertEquals("23514", sqlStateOf("UPDATE account SET balance = -0.01 WHERE account_no = 'ACC1001'"));
    }

    @Test void duplicateTransactionIdIsRejectedByDatabase() throws SQLException {
        assertEquals("NO_ERROR", sqlStateOf("INSERT INTO bank_transaction(transaction_id) VALUES ('T-DUP')"));
        assertEquals("23505", sqlStateOf("INSERT INTO bank_transaction(transaction_id) VALUES ('T-DUP')"));
    }

    @Test void duplicateAccountNumberIsRejected() throws SQLException {
        assertEquals("23505", sqlStateOf("INSERT INTO account(account_no, customer_id) SELECT 'ACC1001', MIN(customer_id) FROM customer"));
    }

    @Test void accountMustBelongToExistingCustomer() throws SQLException {
        assertEquals("23503", sqlStateOf("INSERT INTO account(account_no, customer_id) VALUES ('ACC9', -1)"));
    }

    @Test void invalidAccountStatusIsRejected() throws SQLException {
        assertEquals("23514", sqlStateOf("UPDATE account SET status = 'DORMANT' WHERE account_no = 'ACC1001'"));
    }

    @Test void rejectedOrFailedTransactionNeedsAReason() throws SQLException {
        assertEquals("23514", sqlStateOf("INSERT INTO bank_transaction(transaction_id, status) VALUES ('T-R1', 'REJECTED')"));
        assertEquals("23514", sqlStateOf("INSERT INTO bank_transaction(transaction_id, status) VALUES ('T-F1', 'FAILED')"));
        assertEquals("NO_ERROR", sqlStateOf("INSERT INTO bank_transaction(transaction_id, status, reason_code) VALUES ('T-R2', 'REJECTED', 'INSUFFICIENT_BALANCE')"));
    }

    @Test void invalidRequestCanStillBeStoredAsRejected() throws SQLException {
        assertEquals("NO_ERROR", sqlStateOf("INSERT INTO bank_transaction(transaction_id, txn_type, amount, status, reason_code) " +
                "VALUES ('T-BAD', 'BOGUS', -5, 'REJECTED', 'INVALID_TYPE')"));
    }

    @Test void auditRowMustReferenceARealTransaction() throws SQLException {
        assertEquals("23503", sqlStateOf("INSERT INTO transaction_audit(transaction_id, event_type) VALUES ('NO-SUCH-TXN', 'RECEIVED')"));
    }

    @Test void movementEventsMustCarryAnAmount() throws SQLException {
        assertEquals("NO_ERROR", sqlStateOf("INSERT INTO bank_transaction(transaction_id) VALUES ('T-A1')"));
        assertEquals("23514", sqlStateOf("INSERT INTO transaction_audit(transaction_id, event_type) VALUES ('T-A1', 'DEBITED')"));
    }

    @Test void auditTrailCannotBeModifiedOrDeleted() throws SQLException {
        assertEquals("P0001", sqlStateOf("UPDATE transaction_audit SET details = 'tampered'"));
        assertEquals("P0001", sqlStateOf("DELETE FROM transaction_audit"));
    }

    @Test void failedTransactionNeedsAReasonAndAKnownCategory() throws SQLException {
        assertEquals("NO_ERROR", sqlStateOf("INSERT INTO bank_transaction(transaction_id, status, reason_code) VALUES ('T-F2', 'FAILED', 'TECHNICAL_ERROR')"));
        assertEquals("23514", sqlStateOf("INSERT INTO failed_transaction(transaction_id, error_category, reason) VALUES ('T-F2', 'WEIRD', 'x')"));
        assertEquals("23502", sqlStateOf("INSERT INTO failed_transaction(transaction_id, reason) VALUES ('T-F2', NULL)"));
    }

    @Test void seedBalancesReconcileWithAudit() throws SQLException {
        assertEquals(0, count("SELECT COUNT(*) FROM v_reconciliation_breaks"));
    }

    @Test void reconciliationViewDetectsACorruptedBalance() throws SQLException {
        assertEquals("NO_ERROR", sqlStateOf("UPDATE account SET balance = balance + 1 WHERE account_no = 'ACC1001'"));
        assertEquals(1, count("SELECT COUNT(*) FROM v_reconciliation_breaks"));
    }
}