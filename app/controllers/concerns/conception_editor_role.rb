# ISC-503 — le rôle de session « Lecteur / Éditeur » d'un design, et le signal
# temps réel qui va avec.
#
# Cette vérité vivait dans `Conceptio::BaseController`. Depuis l'epic #1014,
# « Conception » est un outil DU PROJET : ses gestes sont des contrôleurs
# Projecto, gardés par l'appartenance au projet et non plus par le grant de la
# lentille. Les deux portes doivent lire le MÊME état de session — sinon un
# lecteur refusé côté lentille écrirait tranquillement côté projet.
#
# ══ LA RÈGLE DE REFUS DU DESIGN — DEUX QUESTIONS, DANS CET ORDRE ═══════════
#
# Tranchée le 2026-09-04, en réconciliant #1059 (droit de coordination) et
# #1067/#1089 (les gestes du canvas suivent le projet). Les deux lots disaient
# vrai chacun de son côté et se contredisaient sur un point : au bout de quoi
# tombe un porteur du grant, non membre, qui tente une écriture ?
#
#   1. « CE DESIGN EXISTE-T-IL POUR TOI ? » — répond `Project.design_coordination_for`
#      (membre du projet, admin du hub, ou porteur du grant `conceptio` de CE hub).
#      Non → **404**, sur TOUTE surface, lecture comme écriture, écran comme geste
#      du canvas. Jamais 403, jamais une redirection : un refus qui confirme
#      l'existence est une fuite.
#
#   2. « AS-TU LE DROIT D'ÉCRIRE ? » — répond ce module. Un non-membre est
#      Lecteur d'office et ne peut pas en sortir → **le refus canonique du rôle
#      Lecteur** (303 + message en HTML, 403 en JSON — la négociation d'ISC-503,
#      inchangée). Deux exceptions, les gestes de coordination : prochaine étape
#      et passage de phase.
#
# POURQUOI LE REFUS ET PAS UN 404, pour quelqu'un qui porte le grant. Parce que
# la question 1 lui répond OUI, et lui répondre 404 ensuite serait mentir sur ce
# qu'il a sous les yeux : le chantier est listé dans Design Labs, le plan est
# rendu à l'écran, et on lui dirait qu'il n'existe pas. Il chercherait un lien
# cassé au lieu de comprendre qu'il est en lecture seule. Deuxième raison, plus
# dure : les deux gestes de coordination DOIVENT aboutir sur ce même projet. Si
# l'écriture répondait 404, il faudrait faire réapparaître le projet pour deux
# actions et le faire disparaître pour les vingt-deux autres — la résolution
# d'un projet dépendrait de l'action demandée, ce qui est précisément
# l'incohérence qu'on supprime.
#
# La contrepartie, tenue : la question 1 ne s'attendrit jamais. Sans grant et
# sans appartenance, c'est 404 partout — et depuis #1089 c'est vrai aussi sur
# les gestes du canvas, où le refus de grant tombait avant le scoping projet.
module ConceptionEditorRole
  extend ActiveSupport::Concern

  included do
    helper_method :reader_mode?
  end

  private

  # La clé de session est partagée (`conceptio_reader_designs`) : c'est le même
  # état, pas une copie. La renommer casserait les sessions ouvertes pour rien.
  def session_reader?(design_id)
    Array(session[:conceptio_reader_designs]).map(&:to_i).include?(design_id.to_i)
  end

  # #1059 (ISC-950) — LE COORDINATEUR : IL EST LÀ PAR LE GRANT, PAS PAR LE PROJET.
  #
  # Un porteur du grant `conceptio` ouvre en lecture les 37 chantiers design du
  # hub (`Project.design_coordination_for`). Ce droit de coordination ne le fait
  # pas entrer dans le projet pour autant : la question « suis-je membre ? » se
  # pose ici, et se pose à la SPINE — `accessible_to`, la règle inchangée.
  #
  # C'est cette lecture qui rend le rôle Lecteur d'office : il n'y a pas un second
  # mécanisme de lecture seule à tenir, il y a celui d'ISC-503, étendu.
  # Mémoïsé par requête : `reader_mode?` est un `helper_method` que l'éditeur
  # appelle à chaque bouton — une requête par bouton serait une régression muette.
  # #1159 — LA DÉCISION VIT DANS `ConceptionWriteAccess`, PAS ICI. Ce concern est
  # la porte WEB : il lit la session, il rend une redirection. La règle, elle,
  # est partagée avec la porte API (`Api::V1::Projects::DesignBaseController`),
  # qui la rend en 403 + code — même décision, deux rendus.
  # Mémoïsé par requête et par design : `reader_mode?` est un `helper_method` que
  # l'éditeur appelle à chaque bouton — une requête par bouton serait une
  # régression muette.
  def conception_access(design_id)
    @conception_access ||= {}
    @conception_access[design_id.to_i] ||=
      ConceptionWriteAccess.new(user: Current.user, hub: Current.hub, design_id: design_id,
                                session_reader: session_reader?(design_id))
  end

  def coordination_only?(design_id) = conception_access(design_id).coordination_only?

  # Un non-membre est Lecteur D'OFFICE et ne peut pas en sortir : c'est ce que
  # lisent les vues (bandeau, bascule) comme les gardes.
  def reader_mode?(design_id) = conception_access(design_id).reader?

  # Où atterrit un lecteur refusé quand la page d'origine est inconnue. Chaque
  # porte répond pour elle-même (la lentille rentre dans la lentille, l'outil
  # rentre dans le projet).
  def default_editor_fallback_path = root_path

  def ensure_editor!(design_id) = refus_ou_vrai(conception_access(design_id).write_refusal)

  # #1059 (ISC-950) — LA GARDE DES GESTES QUE LE LECTEUR DE SESSION GARDE.
  #
  # Deux refus se ressemblent sans se confondre. Le rôle Lecteur d'ISC-503 est un
  # choix de session d'un MEMBRE : il annote et il commente (ISC-501, « les
  # lecteurs peuvent commenter »), il ne trace pas. La coordination, elle, n'est
  # pas un choix : un non-membre n'écrit RIEN sur le chantier d'un autre — deux
  # gestes exceptés, la prochaine étape et la phase, qui sont les décisions
  # qu'on prend en réunion en regardant l'écran.
  #
  # D'où cette garde-ci, distincte d'`ensure_editor!` : elle ferme au
  # coordinateur ce que le Lecteur de session garde ouvert.
  def ensure_project_member!(design_id)
    return true unless coordination_only?(design_id)

    refuser_ecriture!("conceptio.editor.roles.coordination_read_only")
  end

  # #1059 (ISC-950) — LES DEUX GESTES DE COORDINATION : « prochaine étape » et
  # « passage de phase ». Décision de Michael : en réunion, on note la décision
  # sur le chantier qu'on regarde, sans être membre. Le Lecteur de session, lui,
  # reste refusé — il a CHOISI de ne pas écrire.
  def ensure_coordination_editor!(design_id) = refus_ou_vrai(conception_access(design_id).coordination_refusal)

  def refus_ou_vrai(refusal)
    return true unless refusal

    refuser_ecriture!(ConceptionWriteAccess.translation_key(refusal))
  end

  def refuser_ecriture!(key)
    respond_to do |format|
      # #1384 — le refus DIT ce qu'il refuse : l'éditeur écrit désormais ses
      # créations en JSON (ISC-1481/1482) et affiche ce message sans quitter le
      # plan. Le statut, lui, ne change pas.
      format.json { render json: { error: t(key) }, status: :forbidden }
      format.html do
        redirect_back fallback_location: default_editor_fallback_path,
                      alert: t(key), status: :see_other
      end
    end
    false
  end

  # T7d (ISC-502) — signal de mutation aux sessions connectées : les autres
  # éditeurs rafraîchissent leurs calques sans recharger.
  # Le canal vit au modèle (`Concept.broadcast_change!`), partagé avec l'API.
  def broadcast_conception_change!(design_id, kind: "mutation", payload: {})
    Concept.broadcast_change!(design_id, kind: kind, payload: payload)
  end
end
