package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/DATA-DOG/go-sqlmock"
	"github.com/gin-gonic/gin"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"gorm.io/gorm"
)

func newVersionTestContext(t *testing.T, method, target string, body interface{}) (*gin.Context, *httptest.ResponseRecorder) {
	t.Helper()

	var reader *bytes.Buffer
	if body != nil {
		payload, err := json.Marshal(body)
		require.NoError(t, err)
		reader = bytes.NewBuffer(payload)
	} else {
		reader = bytes.NewBuffer(nil)
	}

	req, err := http.NewRequest(method, target, reader)
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	c, _ := gin.CreateTestContext(w)
	c.Request = req
	return c, w
}

func TestUpdateVersionStoresWindowsMetadataForNewVersion(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("GITHUB_WEBHOOK_SECRET", "")

	db, mock, cleanup := newMockGormDB(t)
	defer cleanup()

	service := NewVersionService(db)
	hash := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

	const (
		releaseURL  = "https://example.com/releases/tag/v2.0.0"
		androidURL  = "https://example.com/download/pt_mate.apk"
		windowsURL  = "https://example.com/download/pt_mate.exe"
		versionName = "2.0.0"
	)

	mock.ExpectBegin()
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs(false, sqlmock.AnyArg(), true).
		WillReturnResult(sqlmock.NewResult(0, 0))
	mock.ExpectQuery(`SELECT \* FROM "app_versions" WHERE version = \$1 ORDER BY "app_versions"."id" LIMIT \$2`).
		WithArgs(versionName, 1).
		WillReturnError(gorm.ErrRecordNotFound)
	mock.ExpectQuery(`INSERT INTO "app_versions"`).
		WithArgs(versionName, "Release notes", releaseURL, androidURL, windowsURL, hash, true, false, true, sqlmock.AnyArg(), sqlmock.AnyArg()).
		WillReturnRows(sqlmock.NewRows([]string{"id"}).AddRow(1))
	mock.ExpectCommit()

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", map[string]interface{}{
		"version":              versionName,
		"release_notes":        "Release notes",
		"download_url":         releaseURL,
		"android_download_url": androidURL,
		"windows_download_url": windowsURL,
		"windows_sha256":       hash,
	})
	service.UpdateVersion(c)

	require.Equal(t, http.StatusOK, w.Code, w.Body.String())
	assert.Contains(t, w.Body.String(), "Version updated successfully")
}

func TestUpdateVersionPreservesWindowsMetadataForExistingVersionWhenOmitted(t *testing.T) {
	gin.SetMode(gin.TestMode)
	t.Setenv("GITHUB_WEBHOOK_SECRET", "")

	db, mock, cleanup := newMockGormDB(t)
	defer cleanup()

	service := NewVersionService(db)
	hash := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	existingCreatedAt := time.Now().Add(-24 * time.Hour)

	const (
		releaseURL  = "https://example.com/releases/tag/v2.0.0"
		androidURL  = "https://example.com/download/pt_mate.apk"
		windowsURL  = "https://example.com/download/pt_mate.exe"
		versionName = "2.0.0"
	)

	mock.ExpectBegin()
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs(false, sqlmock.AnyArg(), true).
		WillReturnResult(sqlmock.NewResult(0, 0))
	mock.ExpectQuery(`SELECT \* FROM "app_versions" WHERE version = \$1 ORDER BY "app_versions"."id" LIMIT \$2`).
		WithArgs(versionName, 1).
		WillReturnRows(sqlmock.NewRows([]string{
			"id", "version", "release_notes", "download_url", "android_download_url",
			"windows_download_url", "windows_sha256", "is_latest", "is_beta", "is_published",
			"created_at", "updated_at",
		}).AddRow(
			7, versionName, "Old notes", releaseURL, androidURL,
			windowsURL, hash, false, false, true,
			existingCreatedAt, existingCreatedAt,
		))
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs(versionName, "Updated notes", releaseURL, androidURL, windowsURL, hash, true, false, true, sqlmock.AnyArg(), sqlmock.AnyArg(), 7).
		WillReturnResult(sqlmock.NewResult(0, 1))
	mock.ExpectCommit()

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/github/version-update", map[string]interface{}{
		"version":              versionName,
		"release_notes":        "Updated notes",
		"download_url":         releaseURL,
		"android_download_url": androidURL,
	})
	service.UpdateVersion(c)

	require.Equal(t, http.StatusOK, w.Code, w.Body.String())
	assert.Contains(t, w.Body.String(), "Version updated successfully")
}

func TestAdminUpdateVersionUpdatesWindowsMetadata(t *testing.T) {
	gin.SetMode(gin.TestMode)

	db, mock, cleanup := newMockGormDB(t)
	defer cleanup()

	service := NewVersionService(db)
	createdAt := time.Now().Add(-24 * time.Hour)
	updatedAt := time.Now().Add(-time.Hour)
	newHash := "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
	newWindowsURL := "https://example.com/download/pt_mate-2.0.0.exe"

	mock.ExpectBegin()
	mock.ExpectQuery(`SELECT \* FROM "app_versions" WHERE "app_versions"."id" = \$1 ORDER BY "app_versions"."id" LIMIT \$2`).
		WithArgs("7", 1).
		WillReturnRows(sqlmock.NewRows([]string{
			"id", "version", "release_notes", "download_url", "android_download_url",
			"windows_download_url", "windows_sha256", "is_latest", "is_beta", "is_published",
			"created_at", "updated_at",
		}).AddRow(
			7, "2.0.0", "Notes", "https://example.com/releases/tag/v2.0.0", "https://example.com/download/pt_mate.apk",
			"https://old.example.com/pt_mate.exe", "oldhash", false, false, true,
			createdAt, updatedAt,
		))
	mock.ExpectExec(`UPDATE "app_versions" SET`).
		WithArgs("2.0.0", "Notes", "https://example.com/releases/tag/v2.0.0", "https://example.com/download/pt_mate.apk", newWindowsURL, newHash, false, false, true, sqlmock.AnyArg(), sqlmock.AnyArg(), 7).
		WillReturnResult(sqlmock.NewResult(0, 1))
	mock.ExpectCommit()

	c, w := newVersionTestContext(t, http.MethodPost, "/api/v1/admin/versions/7", map[string]interface{}{
		"windows_download_url": newWindowsURL,
		"windows_sha256":       newHash,
	})
	c.Params = gin.Params{{Key: "id", Value: "7"}}
	service.AdminUpdateVersion(c)

	require.Equal(t, http.StatusOK, w.Code, w.Body.String())
	assert.Contains(t, w.Body.String(), "Version updated successfully")
}
