package controllers

import (
	"context"
	"database/sql/driver"
	"errors"
	"net"
	"strings"
	"time"

	"financial-tracker-backend/config"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"gorm.io/gorm"
)

func requestDB(c *gin.Context) *gorm.DB {
	return config.DB.WithContext(c.Request.Context())
}

func databaseError(c *gin.Context, err error) {
	var pgErr *pgconn.PgError
	var connectionError net.Error
	if errors.Is(err, context.DeadlineExceeded) || errors.Is(err, driver.ErrBadConn) ||
		pgconn.SafeToRetry(err) || errors.As(err, &connectionError) ||
		(errors.As(err, &pgErr) && (strings.HasPrefix(pgErr.Code, "08") ||
			strings.HasPrefix(pgErr.Code, "57P0") || pgErr.Code == "57014")) {
		utils.ServiceUnavailableResponse(c)
		return
	}
	utils.InternalErrorResponse(c)
}

func mutationKey(c *gin.Context) (string, bool) {
	key := c.GetHeader("Idempotency-Key")
	if _, err := uuid.Parse(key); err != nil {
		utils.ValidationErrorResponse(c, "Idempotency-Key harus UUID")
		return "", false
	}
	return key, true
}
func domainError(c *gin.Context, err error) {
	switch {
	case errors.Is(err, services.ErrIdempotencyConflict):
		utils.ConflictResponse(c, err.Error(), nil)
	case errors.Is(err, services.ErrWalletNotFound), errors.Is(err, services.ErrTransactionNotFound), errors.Is(err, services.ErrCategoryNotFound), errors.Is(err, services.ErrReserveNotFound), errors.Is(err, services.ErrBillNotFound):
		utils.NotFoundResponse(c, err.Error())
	case errors.Is(err, services.ErrInvalidInput), errors.Is(err, services.ErrInsufficientBalance), errors.Is(err, services.ErrWalletArchived), errors.Is(err, services.ErrInvalidCategory), errors.Is(err, services.ErrCategoryTypeMismatch), errors.Is(err, services.ErrSameWalletTransfer), errors.Is(err, services.ErrAlreadyReversed), errors.Is(err, services.ErrCannotReverseReversal), errors.Is(err, services.ErrCannotArchiveDefault), errors.Is(err, services.ErrWalletHasBalance), errors.Is(err, services.ErrWalletHasHistory), errors.Is(err, services.ErrWalletHasActiveReserves),
		errors.Is(err, services.ErrReserveFunds), errors.Is(err, services.ErrReserveClose):
		utils.UnprocessableResponse(c, err.Error(), nil)
	default:
		databaseError(c, err)
	}
}
func queryDates(c *gin.Context) (*time.Time, *time.Time, bool) {
	var start, end *time.Time
	for key, ptr := range map[string]**time.Time{"start_date": &start, "end_date": &end} {
		if raw := c.Query(key); raw != "" {
			t, err := time.Parse(time.RFC3339, raw)
			if err != nil {
				utils.ValidationErrorResponse(c, "Tanggal harus RFC3339")
				return nil, nil, false
			}
			*ptr = &t
		}
	}
	if start != nil && end != nil && !end.After(*start) {
		utils.ValidationErrorResponse(c, "Akhir periode harus setelah awal")
		return nil, nil, false
	}
	return start, end, true
}
