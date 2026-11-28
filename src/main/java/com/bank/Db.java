package com.bank;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;

public final class Db {
    private static final String URL  = env("DB_URL",  "jdbc:postgresql://localhost:5432/bankdb");
    private static final String USER = env("DB_USER", "postgres");
    private static final String PASS = env("DB_PASS", "postgres");

    private Db() { }

    private static String env(String key, String fallback) {
        String v = System.getenv(key);
        return v == null || v.isBlank() ? fallback : v;
    }

    public static Connection open() throws SQLException {
        return DriverManager.getConnection(URL, USER, PASS);
    }
}