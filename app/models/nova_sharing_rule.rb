# Governs Nova's cross-hub knowledge bridge (ISC-33). A row = this project opts in to
# expose its data to the network; Nova may then surface its experience to OTHER hubs.
# Without a row, a project's data never leaves its hub (preserves ISC-40 isolation).
class NovaSharingRule < ApplicationRecord
  belongs_to :project
  belongs_to :shared_by, class_name: "User", optional: true

  validates :project_id, uniqueness: true
end
