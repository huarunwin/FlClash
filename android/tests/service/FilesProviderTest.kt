package com.follow.clash.service

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FilesProviderTest {
    private val root = File("/data/user/0/com.follow.clash/files")

    @Test
    fun `only embedded storage hides usage files and tailscale state`() {
        for (path in listOf("usage.sqlite", "usage.sqlite-wal", "usage.sqlite-shm", "tailscale/state")) {
            assertTrue(isProtectedFilesProviderPath(root, File(root, path), embedded = true))
            assertFalse(isProtectedFilesProviderPath(root, File(root, path), embedded = false))
        }
    }

    @Test
    fun `hides host state and MITM CA files`() {
        assertTrue(isProtectedFilesProviderPath(root, File(root, "database.sqlite")))
        assertTrue(isProtectedFilesProviderPath(root, File(root, "database.sqlite-wal")))
        assertTrue(isProtectedFilesProviderPath(root, File(root, "shared_preferences.json")))
        assertTrue(isProtectedFilesProviderPath(root, File(root, "FlClash.lock")))
        assertTrue(isProtectedFilesProviderPath(root, File(root, "mitm/ca.key")))
        assertTrue(isProtectedFilesProviderPath(root, File(root, "mitm/ca.crt")))
        assertTrue(isProtectedFilesProviderPath(root, File(root, "mitm/.ca.key.123.tmp")))
        assertTrue(isProtectedFilesProviderPath(root, File("/etc/hosts")))
    }

    @Test
    fun `keeps mitm modules and resources visible`() {
        assertFalse(isProtectedFilesProviderPath(root, root))
        assertFalse(isProtectedFilesProviderPath(root, File(root, "mitm")))
        assertFalse(isProtectedFilesProviderPath(root, File(root, "mitm/modules")))
        assertFalse(isProtectedFilesProviderPath(root, File(root, "mitm/modules/1.txt")))
        assertFalse(isProtectedFilesProviderPath(root, File(root, "mitm/resources")))
        assertFalse(isProtectedFilesProviderPath(root, File(root, "mitm/resources/script.js")))
        assertFalse(isProtectedFilesProviderPath(root, File(root, "profiles/1.yaml")))
    }
}
