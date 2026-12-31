module Projects
  # Epic #1014 (ISC-843) — la porte stable vers l'outil « Conception » d'un projet
  # design. La page de l'outil est celle de son recordable racine (`/concepts/:id`,
  # la scène `Concept`) ; cette racine n'existe pas forcément encore, et un lien
  # ne peut pas connaître son id. On la pose à la demande — exactement ce que fait
  # déjà l'éditeur (`Projects::ConceptionEditorsController#concept_recording_for`) — puis
  # on renvoie sur l'URL canonique.
  class ConceptionsController < DesignBaseController
    def show
      redirect_to concept_path(concept_recording)
    end

    private

    # #1059 — LA SEULE ÉCRITURE QU'UN COORDINATEUR DÉCLENCHE, ET ELLE EST ASSUMÉE.
    #
    # `plan` n'est pas dans `Project::DEFAULT_TOOLS` : un chantier neuf n'a pas de
    # scène tant que personne n'a ouvert la Conception. Un porteur du grant qui
    # clique une ligne de Design Labs sur un chantier tout frais pose donc la
    # RACINE de l'outil, à son nom.
    #
    # Refuser aurait coûté plus cher que d'accepter : le coordinateur recevrait un
    # 404 sur exactement les chantiers dont on parle en réunion — les nouveaux. Et
    # ce qui est écrit n'est pas du contenu de conception, c'est le contenant :
    # l'outil qu'un projet design est censé porter, vide. Mesuré et nommé ici
    # plutôt que découvert en production.
    #
    # #1170 (ISC-1072) — L'ÉCART EST MAINTENANT DÉCLARÉ, pas subi. La garde
    # d'écriture au modèle refuserait cette pose de racine à un coordinateur non
    # membre ; or c'est exactement l'écart qu'ISC-950 a assumé trois jours plus
    # tôt, et la porte de cet écran reste `design_coordination_for` (un simple
    # lecteur du hub n'y entre pas, il tombe en 404 sur `set_design`). On le dit
    # donc à la garde, au lieu de laisser deux décisions se contredire.
    def concept_recording
      root = @design.tools.find_by(kind: "plan")&.root_recording
      root ||= ProjectWriteGuarded.action_governed_elsewhere do
        @design.install_tool!(kind: "plan", creator: Current.user).root_recording
      end
      raise ActiveRecord::RecordNotFound unless root&.recordable_type == "Concept"
      root
    end
  end
end
