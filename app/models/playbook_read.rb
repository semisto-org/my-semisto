# « J'ai lu » — la trace qu'une personne a lu une page clé (ROI, prise de
# décision, rôles…). Une ligne par personne et par page.
class PlaybookRead < ApplicationRecord
  belongs_to :playbook_page
  belongs_to :user

  validates :user_id, uniqueness: { scope: :playbook_page_id }
end
