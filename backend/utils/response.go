package utils

import (
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// APIResponse is the standard response structure
type APIResponse struct {
	Success   bool        `json:"success"`
	Message   string      `json:"message,omitempty"`
	Data      interface{} `json:"data,omitempty"`
	Error     *ErrorData  `json:"error,omitempty"`
	RequestID string      `json:"request_id"`
}

// ErrorData contains error details
type ErrorData struct {
	Code    string      `json:"code"`
	Message string      `json:"message"`
	Details interface{} `json:"details,omitempty"`
}

// PaginationData contains pagination metadata
type PaginationData struct {
	Page       int  `json:"page"`
	Limit      int  `json:"limit"`
	TotalItems int  `json:"total_items"`
	TotalPages int  `json:"total_pages"`
	HasNext    bool `json:"has_next"`
	HasPrev    bool `json:"has_prev"`
}

// Common error codes
const (
	ErrCodeValidation         = "VALIDATION_ERROR"
	ErrCodeUnauthorized       = "UNAUTHORIZED"
	ErrCodeForbidden          = "FORBIDDEN"
	ErrCodeNotFound           = "NOT_FOUND"
	ErrCodeConflict           = "CONFLICT"
	ErrCodeUnprocessable      = "UNPROCESSABLE_ENTITY"
	ErrCodeRateLimit          = "RATE_LIMIT_EXCEEDED"
	ErrCodeInternal           = "INTERNAL_ERROR"
	ErrCodeInsufficientFunds  = "INSUFFICIENT_FUNDS"
	ErrCodeWalletArchived     = "WALLET_ARCHIVED"
	ErrCodeInvalidTransaction = "INVALID_TRANSACTION"
)

// GetRequestID retrieves or generates a request ID
func GetRequestID(c *gin.Context) string {
	// Try to get existing request ID from context
	if reqID, exists := c.Get("request_id"); exists {
		if id, ok := reqID.(string); ok {
			return id
		}
	}

	// Try to get from header (X-Request-ID)
	if reqID := c.GetHeader("X-Request-ID"); reqID != "" {
		c.Set("request_id", reqID)
		return reqID
	}

	// Generate new UUID
	reqID := uuid.New().String()
	c.Set("request_id", reqID)
	return reqID
}

// SuccessResponse sends a successful API response
func SuccessResponse(c *gin.Context, statusCode int, message string, data interface{}) {
	c.JSON(statusCode, APIResponse{
		Success:   true,
		Message:   message,
		Data:      data,
		RequestID: GetRequestID(c),
	})
}

// ErrorResponse sends an error API response
func ErrorResponse(c *gin.Context, statusCode int, code string, message string, details interface{}) {
	c.JSON(statusCode, APIResponse{
		Success: false,
		Error: &ErrorData{
			Code:    code,
			Message: message,
			Details: details,
		},
		RequestID: GetRequestID(c),
	})
}

// ValidationErrorResponse sends a validation error response
func ValidationErrorResponse(c *gin.Context, details interface{}) {
	ErrorResponse(c, 400, ErrCodeValidation, "Validation failed", details)
}

// UnauthorizedResponse sends an unauthorized response
func UnauthorizedResponse(c *gin.Context, message string) {
	if message == "" {
		message = "Authentication required"
	}
	ErrorResponse(c, 401, ErrCodeUnauthorized, message, nil)
}

// ForbiddenResponse sends a forbidden response
func ForbiddenResponse(c *gin.Context, message string) {
	if message == "" {
		message = "Access denied"
	}
	ErrorResponse(c, 403, ErrCodeForbidden, message, nil)
}

// NotFoundResponse sends a not found response
func NotFoundResponse(c *gin.Context, message string) {
	if message == "" {
		message = "Resource not found"
	}
	ErrorResponse(c, 404, ErrCodeNotFound, message, nil)
}

// ConflictResponse sends a conflict response
func ConflictResponse(c *gin.Context, message string, details interface{}) {
	if message == "" {
		message = "Resource conflict"
	}
	ErrorResponse(c, 409, ErrCodeConflict, message, details)
}

// UnprocessableResponse sends an unprocessable entity response
func UnprocessableResponse(c *gin.Context, message string, details interface{}) {
	if message == "" {
		message = "Business rule violation"
	}
	ErrorResponse(c, 422, ErrCodeUnprocessable, message, details)
}

// InternalErrorResponse sends a generic internal error response (no sensitive details)
func InternalErrorResponse(c *gin.Context) {
	ErrorResponse(c, 500, ErrCodeInternal, "Internal server error", nil)
}

func ServiceUnavailableResponse(c *gin.Context) {
	ErrorResponse(c, 503, "SERVICE_UNAVAILABLE", "Layanan sementara tidak tersedia", nil)
}

// CalculatePagination calculates pagination metadata
func CalculatePagination(page, limit, totalItems int) PaginationData {
	if page < 1 {
		page = 1
	}
	if limit < 1 {
		limit = 20
	}
	if limit > 100 {
		limit = 100
	}

	totalPages := (totalItems + limit - 1) / limit
	if totalPages < 1 {
		totalPages = 1
	}

	return PaginationData{
		Page:       page,
		Limit:      limit,
		TotalItems: totalItems,
		TotalPages: totalPages,
		HasNext:    page < totalPages,
		HasPrev:    page > 1,
	}
}

// PaginatedResponse sends a paginated response
func PaginatedResponse(c *gin.Context, message string, items interface{}, pagination PaginationData) {
	SuccessResponse(c, 200, message, gin.H{
		"items":      items,
		"pagination": pagination,
	})
}
