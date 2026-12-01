# La racine de l'outil « Rétrospective » d'un projet (2026-10-27) : elle porte
# les rétros du projet (fin de projet, suivi à 1 an…), comme un tableau de
# messages porte ses messages.
class RetrospectiveBoard < ApplicationRecord
  include Recordable
end
