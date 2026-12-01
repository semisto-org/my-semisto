class NeedleUpdate < ApplicationRecord
  STATUSES = %w[on_track some_risk concerned].freeze
  COLORS = { "on_track" => "bg-green-100 text-green-700", "some_risk" => "bg-amber-100 text-amber-700", "concerned" => "bg-red-100 text-red-700" }.freeze

  belongs_to :project
  belongs_to :person, class_name: "User"

  validates :status, inclusion: { in: STATUSES }

  def label = I18n.t("needle.#{status}", default: status)
  def color = COLORS[status]
end
