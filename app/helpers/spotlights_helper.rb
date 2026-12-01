# #1062 (ISC-961/964) — La lecture des mis en avant d'un projet.
#
# Elle passe par `Recording.visible_to`, comme partout ailleurs : un élément
# archivé, jeté, ou vivant dans un projet qu'on ne voit pas n'apparaît jamais
# dans la section — la règle de visibilité est enforcée en SQL, jamais par un
# post-filtrage Ruby qui laisserait passer une fuite au premier oubli.
#
# Le hub vient du PROJET et non de `Current.hub` : le partial est rendu par deux
# contrôleurs (la page du projet, et la réponse Turbo de `recordings#spotlight`),
# et faire dépendre l'isolation d'un attribut de requête, c'est la faire dépendre
# de celui qui appelle.
module SpotlightsHelper
  def spotlighted_recordings(project)
    Recording.visible_to(Current.user, project.hub)
             .where(bucket_id: project.id)
             .active
             .spotlighted
             .preload(:recordable, :bucket)
  end
end
