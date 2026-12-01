# Un auteur de page, montré en tête de page (avatar et prénom). Un auteur est
# abonné à la page : il est prévenu de chaque commentaire.
class PlaybookPageAuthor < ApplicationRecord
  belongs_to :playbook_page
  belongs_to :user

  validates :user_id, uniqueness: { scope: :playbook_page_id }
end
