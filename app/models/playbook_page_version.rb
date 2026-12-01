# La version d'AVANT d'une page, gardée à chaque modification : qui, quand, et
# le titre et le corps tels qu'ils étaient. L'historique se lit de la plus
# récente à la plus ancienne, avec la comparaison à la version suivante.
class PlaybookPageVersion < ApplicationRecord
  belongs_to :playbook_page
  belongs_to :author, class_name: "User"
end
