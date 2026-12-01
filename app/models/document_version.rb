class DocumentVersion < ApplicationRecord
  belongs_to :document
  belongs_to :author, class_name: "User"
end
