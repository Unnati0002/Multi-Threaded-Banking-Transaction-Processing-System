package com.bank;

public record TxnResult(String transactionId, String status, String reasonCode, String reasonText, boolean duplicate) {
    public boolean isSuccess() {
        return "SUCCESS".equals(status);
    }
}