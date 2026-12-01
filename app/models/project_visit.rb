# La trace « j'étais là » de l'accueil (article 1159 : « up to 10 recently
# visited projects »). Une ligne par paire personne/projet, seule la récence
# bouge. SURTOUT PAS une ProjectMembership : l'adhésion est un objet de
# contrôle d'accès, une visite ne doit jamais en créer une.
class ProjectVisit < ApplicationRecord
  belongs_to :user
  belongs_to :project

  def self.touch_visit(user:, project:)
    # `record_timestamps` remplit created_at/updated_at tout seul — les passer
    # ici doublonnerait le SET du ON CONFLICT (« multiple assignments »).
    upsert({ user_id: user.id, project_id: project.id, visited_at: Time.current },
           unique_by: %i[user_id project_id], update_only: %i[visited_at])
  end
end
