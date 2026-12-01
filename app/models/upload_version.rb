# ISC-151 — a superseded version of an Upload's file. Holds the previous blob so
# "See all versions" can list and re-download the file's history.
class UploadVersion < ApplicationRecord
  belongs_to :upload, inverse_of: :upload_versions
  belongs_to :author, class_name: "User"
  has_one_attached :file
end
