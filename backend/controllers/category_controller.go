package controllers

import (
	"errors"
	"net/http"

	"financial-tracker-backend/config"
	"financial-tracker-backend/models"
	"financial-tracker-backend/services"
	"financial-tracker-backend/utils"

	"github.com/gin-gonic/gin"
)

// ListCategories handles GET /api/v1/categories
func ListCategories(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	categoryType := c.Query("type")
	includeArchived := c.Query("include_archived") == "true"

	catService := services.NewCategoryService(config.DB)
	categories, err := catService.ListCategories(userID.(string), categoryType, includeArchived)
	if err != nil {
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Categories retrieved", gin.H{
		"categories": categories,
	})
}

// CreateCategory handles POST /api/v1/categories
func CreateCategory(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	var input models.CreateCategoryInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	catService := services.NewCategoryService(config.DB)
	category, err := catService.CreateCategory(userID.(string), input)
	if err != nil {
		if errors.Is(err, services.ErrCategoryExists) {
			utils.ConflictResponse(c, "Category with this name already exists for this type", nil)
			return
		}
		utils.ErrorResponse(c, http.StatusBadRequest, utils.ErrCodeValidation, err.Error(), nil)
		return
	}

	utils.SuccessResponse(c, http.StatusCreated, "Category created", category)
}

// GetCategory handles GET /api/v1/categories/:id
func GetCategory(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	categoryID := c.Param("id")

	var category models.Category
	if err := config.DB.Where("id = ? AND user_id = ?", categoryID, userID.(string)).First(&category).Error; err != nil {
		utils.NotFoundResponse(c, "Category not found")
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Category retrieved", category)
}

// UpdateCategory handles PATCH /api/v1/categories/:id
func UpdateCategory(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	categoryID := c.Param("id")

	var input models.UpdateCategoryInput
	if err := c.ShouldBindJSON(&input); err != nil {
		utils.ValidationErrorResponse(c, err.Error())
		return
	}

	catService := services.NewCategoryService(config.DB)
	category, err := catService.UpdateCategory(userID.(string), categoryID, input)
	if err != nil {
		if errors.Is(err, services.ErrCategoryNotFound) {
			utils.NotFoundResponse(c, "Category not found")
			return
		}
		if errors.Is(err, services.ErrCannotModifySystemCat) {
			utils.ForbiddenResponse(c, "Cannot modify system category")
			return
		}
		if errors.Is(err, services.ErrCategoryExists) {
			utils.ConflictResponse(c, "Category name already exists for this type", nil)
			return
		}
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Category updated", category)
}

// ArchiveCategory handles POST /api/v1/categories/:id/archive
func ArchiveCategory(c *gin.Context) {
	userID, exists := c.Get("user_id")
	if !exists {
		utils.UnauthorizedResponse(c, "Authentication required")
		return
	}

	categoryID := c.Param("id")

	catService := services.NewCategoryService(config.DB)
	err := catService.ArchiveCategory(userID.(string), categoryID)
	if err != nil {
		if errors.Is(err, services.ErrCategoryNotFound) {
			utils.NotFoundResponse(c, "Category not found")
			return
		}
		if errors.Is(err, services.ErrCannotModifySystemCat) {
			utils.ForbiddenResponse(c, "Cannot archive system category")
			return
		}
		utils.InternalErrorResponse(c)
		return
	}

	utils.SuccessResponse(c, http.StatusOK, "Category archived", nil)
}
