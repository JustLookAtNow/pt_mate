package com.github.justlookatnow.ptmate

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class AndroidUpdateInstallerTest {
    @get:Rule
    val temporaryFolder = TemporaryFolder()

    private val expectedPackage = "com.github.justlookatnow.ptmate"

    private fun downloadedFile(): File =
        temporaryFolder.newFile("update.apk").apply { writeText("archive") }

    @Test
    fun acceptsMatchingPackageWithoutCheckingVersion() {
        // The archive reader supplies package identity only; version policy belongs to Android.
        assertTrue(matchesUpdatePackage(downloadedFile(), expectedPackage) { expectedPackage })
    }

    @Test
    fun rejectsDifferentPackage() {
        assertFalse(matchesUpdatePackage(downloadedFile(), expectedPackage) { "com.example.other" })
    }

    @Test
    fun rejectsUnparseableArchive() {
        assertFalse(matchesUpdatePackage(downloadedFile(), expectedPackage) { null })
    }

    @Test
    fun rejectsMissingOrEmptyFileWithoutReadingArchive() {
        val missing = File(temporaryFolder.root, "missing.apk")
        val empty = temporaryFolder.newFile("empty.apk")
        for (file in listOf(missing, empty)) {
            assertFalse(matchesUpdatePackage(file, expectedPackage) {
                error("Missing or empty file should not be parsed")
            })
        }
    }
}
