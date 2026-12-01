# 7b.4-V1.x T1 (ISC-515) — une note prise SUR LE TERRAIN, géolocalisée. Elle se
# saisit au téléphone, une main sur le portail, et se retrouve à sa place sur le
# plan (projection via le géoréférencement de la scène, ISC-500).
class ObservationNote < ApplicationRecord
  include Recordable

  validates :body, presence: true
  validates :latitude, numericality: { greater_than_or_equal_to: -90, less_than_or_equal_to: 90 }, allow_nil: true
  validates :longitude, numericality: { greater_than_or_equal_to: -180, less_than_or_equal_to: 180 }, allow_nil: true
  validate :coordinates_come_in_pairs

  def located? = latitude.present? && longitude.present?

  def captured_on = (captured_at || created_at)&.in_time_zone

  private

  def coordinates_come_in_pairs
    return if latitude.blank? == longitude.blank?
    errors.add(:longitude, :blank)
  end
end
