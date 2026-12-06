package com.example.appx;

import static org.junit.jupiter.api.Assertions.assertEquals;
import org.junit.jupiter.api.Test;

class AppxTest {
    @Test
    void name() { assertEquals("app-x", Appx.name()); }
}
