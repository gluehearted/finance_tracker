package services

import (
	"errors"
	"strings"

	"financial-tracker-backend/models"

	"gorm.io/gorm"
)

var (
	ErrCategoryNotFound      = errors.New("category not found")
	ErrCategoryExists        = errors.New("category with this name already exists for this type")
	ErrCannotModifySystemCat = errors.New("cannot modify or archive a system category")
)

type CategoryService struct {
	db *gorm.DB
}

func NewCategoryService(db *gorm.DB) *CategoryService {
	return &CategoryService{db: db}
}

// ListCategories returns all categories for a user filtered by type and archive status
func (s *CategoryService) ListCategories(userID, categoryType string, includeArchived bool) ([]models.Category, error) {
	query := s.db.Where("user_id = ?", userID)

	if categoryType != "" {
		query = query.Where("type = ?", categoryType)
	}
	if !includeArchived {
		query = query.Where("is_archived = ?", false)
	}

	var categories []models.Category
	if err := query.Order("is_system DESC, name ASC").Find(&categories).Error; err != nil {
		return nil, err
	}
	return categories, nil
}

func (s *CategoryService) CreateCategory(userID string, input models.CreateCategoryInput) (*models.Category, error) {
	name := strings.TrimSpace(input.Name)
	if name == "" || (input.Type != models.CategoryIncome && input.Type != models.CategoryExpense) {
		return nil, ErrInvalidInput
	}
	return mutate(s.db, userID, "", "category.create", input, func(tx *gorm.DB) (*models.Category, error) {
		var count int64
		if err := tx.Model(&models.Category{}).Where("user_id = ? AND type = ? AND LOWER(name) = ?", userID, input.Type, strings.ToLower(name)).Count(&count).Error; err != nil {
			return nil, err
		}
		if count > 0 {
			return nil, ErrCategoryExists
		}
		cat := models.Category{UserID: userID, Name: name, Type: input.Type, Icon: input.Icon}
		return &cat, tx.Create(&cat).Error
	})
}
func (s *CategoryService) UpdateCategory(userID, id string, input models.UpdateCategoryInput) (*models.Category, error) {
	return mutate(s.db, userID, "", "category.update", input, func(tx *gorm.DB) (*models.Category, error) {
		var cat models.Category
		if err := tx.Where("user_id = ? AND id = ?", userID, id).First(&cat).Error; err != nil {
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return nil, ErrCategoryNotFound
			}
			return nil, err
		}
		if cat.IsSystem {
			return nil, ErrCannotModifySystemCat
		}
		if input.Name != nil {
			name := strings.TrimSpace(*input.Name)
			if name == "" {
				return nil, ErrInvalidInput
			}
			var count int64
			if err := tx.Model(&models.Category{}).Where("user_id = ? AND type = ? AND LOWER(name) = ? AND id <> ?", userID, cat.Type, strings.ToLower(name), id).Count(&count).Error; err != nil {
				return nil, err
			}
			if count > 0 {
				return nil, ErrCategoryExists
			}
			cat.Name = name
		}
		if input.Icon != nil {
			cat.Icon = *input.Icon
		}
		return &cat, tx.Save(&cat).Error
	})
}
func (s *CategoryService) ArchiveCategory(userID, id string) error {
	_, err := mutate(s.db, userID, "", "category.archive", id, func(tx *gorm.DB) (*models.Category, error) {
		var cat models.Category
		if err := tx.Where("user_id = ? AND id = ?", userID, id).First(&cat).Error; err != nil {
			if errors.Is(err, gorm.ErrRecordNotFound) {
				return nil, ErrCategoryNotFound
			}
			return nil, err
		}
		if cat.IsSystem {
			return nil, ErrCannotModifySystemCat
		}
		cat.IsArchived = true
		return &cat, tx.Save(&cat).Error
	})
	return err
}
