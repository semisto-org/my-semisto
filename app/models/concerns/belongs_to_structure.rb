# Structures juridiques — phase 2 (#405). Rattachement d'un enregistrement du hub à
# une STRUCTURE (ASBL, SRL…), avec le patron figé en phase 1 sur `Expense` :
#
#   • défaut AUTOMATIQUE au niveau modèle — tout chemin de création existant (UI,
#     API, imports, jobs, fixtures) reste valide sans être modifié un par un ;
#   • isolation (ISC-204) — la structure appartient au MÊME hub que l'objet.
#
# Le modèle qui l'inclut doit répondre à `hub` / `hub_id`.
module BelongsToStructure
  extend ActiveSupport::Concern

  included do
    belongs_to :structure
    before_validation -> { self.structure ||= Structure.default_for(hub) if hub }
    validate :structure_in_hub
  end

  private

  def structure_in_hub
    errors.add(:structure, :invalid) if structure && structure.hub_id != hub_id
  end
end
