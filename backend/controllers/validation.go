package controllers

import (
	"errors"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"time"
)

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
	case errors.Is(err, services.ErrWalletNotFound), errors.Is(err, services.ErrTransactionNotFound), errors.Is(err, services.ErrCategoryNotFound):
		utils.NotFoundResponse(c, err.Error())
	case errors.Is(err, services.ErrInvalidInput), errors.Is(err, services.ErrInsufficientBalance), errors.Is(err, services.ErrWalletArchived), errors.Is(err, services.ErrInvalidCategory), errors.Is(err, services.ErrCategoryTypeMismatch), errors.Is(err, services.ErrSameWalletTransfer), errors.Is(err, services.ErrAlreadyReversed), errors.Is(err, services.ErrCannotReverseReversal), errors.Is(err, services.ErrCannotArchiveDefault), errors.Is(err, services.ErrWalletHasBalance), errors.Is(err, services.ErrWalletHasHistory):
		utils.UnprocessableResponse(c, err.Error(), nil)
	default:
		utils.InternalErrorResponse(c)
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
