module Conception
  # Epic #1014 (ISC-848, Phase 4) — SOCLE DES GESTES DU CANVAS de l'outil
  # « Conception » d'un projet design.
  #
  # Ces contrôleurs vivaient sous `Conceptio::BaseController`, donc sous
  # `InterfaceController` et son `interface_key = "conceptio"`. Ils n'ont pourtant
  # jamais servi la lentille : ce sont les ÉCRITURES DE L'OUTIL d'un projet,
  # appelées depuis l'éditeur. #1067 avait dû neutraliser le refus de grant module
  # par module (`Conceptio::ProjectGoverned`, un `guard_interface_access = nil`
  # posé sur onze contrôleurs) parce que la garde de la lentille tombait AVANT le
  # scoping projet, et refusait à un membre du projet ce qu'il avait le droit de
  # faire. La phase 4 retire la cause plutôt que le symptôme : plus d'héritage de
  # lentille, donc plus rien à neutraliser — et le module a disparu avec.
  #
  # ── LA GARDE : RECORDING + PROJET, ET RIEN D'AUTRE ────────────────────────
  #
  # On résout le recording dans le hub courant, borné aux projets design que
  # l'utilisateur COORDONNE (`Project.design_coordination_for` : membre du projet,
  # admin du hub, ou porteur du grant `conceptio` de ce hub — #1059, ISC-949). La
  # borne est le SCOPE, jamais un post-filtrage Ruby, et elle vit au modèle : une
  # garde qui ne vivrait qu'ici serait contournée par l'API polymorphe.
  #
  # POURQUOI PAS `openable_recordings` (#1170), qui est pourtant devenu le défaut
  # de `visible_recording!`. Parce que #1170 a ouvert la LECTURE d'un projet à
  # tout membre du hub — « il n'y a pas de projet secret dans Terranova » — et
  # que ces endpoints-ci ÉCRIVENT. Les résoudre sur `openable_by` ferait entrer
  # n'importe quel membre du hub dans le canvas d'un chantier dont il n'est pas
  # membre, exactement l'inverse de ce que #1170 dit (« lire n'est pas écrire » :
  # la frontière d'écriture reste `ProjectWriteGuarded` / l'appartenance). Le
  # scope de coordination est donc le bon, et c'est celui d'aujourd'hui —
  # la phase 4 DÉPLACE une garde, elle ne l'élargit ni ne la rétrécit.
  #
  # ── LES DEUX QUESTIONS, DANS CET ORDRE ────────────────────────────────────
  #
  #   1. « Ce design existe-t-il pour toi ? » → `design_recording!`. Non → 404,
  #      sur toute surface, lecture comme écriture. Jamais 403 : un refus qui
  #      confirme l'existence est une fuite.
  #   2. « As-tu le droit d'écrire ? » → `ConceptionEditorRole` (rôle Lecteur de
  #      session, ISC-503 ; coordinateur non-membre, ISC-950). La règle entière
  #      et son motif vivent en tête de ce concern — un seul endroit.
  class BaseController < ApplicationController
    include ConceptionEditorRole

    before_action :require_hub

    private

    # LA PORTE UNIQUE. La règle vit au MODÈLE (`Project.design_coordination_for`),
    # pas ici : hub ∩ `kind: design` ∩ actif ∩ (membre | admin | grant).
    def hub_design_projects = Project.design_coordination_for(Current.user, current_hub)

    # Les recordings du canvas vivant dans un projet design que l'on coordonne.
    def design_recordings
      Recording.in_hub(current_hub).where(bucket_id: hub_design_projects.select(:id))
    end

    # Un recording du canvas (Concept/Patch/CanvasFeature/…) de ces projets-là —
    # sinon 404, comme partout.
    def design_recording!(type, id)
      design_recordings.active.where(recordable_type: type).find(id)
    end

    # La scène d'un design : la racine de l'outil `plan`. Les gestes qui
    # reçoivent un design (et non un recording du canvas) en ont besoin pour
    # revenir à l'éditeur.
    def concept_recording_of(design)
      root = design.tools.find_by(kind: "plan")&.root_recording
      raise ActiveRecord::RecordNotFound unless root&.recordable_type == "Concept"
      root
    end

    # Un refus d'écriture rentre dans le PROJET, jamais dans la lentille : le
    # geste partait de l'éditeur de ce chantier-là. Sans design résolu (une
    # requête forgée), la racine — on ne fabrique pas un lien vers un projet
    # qu'on vient de refuser.
    def default_editor_fallback_path = root_path

    # #1384 (ISC-1481/1482) — LA RÉPONSE D'UNE CRÉATION DU CANVAS.
    #
    # Poser un plant, fermer un tracé, poser un élément ou un commentaire
    # répondait par une redirection vers l'éditeur, c'est-à-dire par un
    # rechargement complet : la caméra repartait de zéro à chaque geste, et l'on
    # recadrait 87 fois pour placer 87 plants sur un plan zoomé. L'éditeur écrit
    # désormais ces gestes en `fetch` JSON et rafraîchit la scène sans naviguer ;
    # la redirection reste, telle quelle, pour un client HTML sans JavaScript.
    #
    # `url` : le panneau à ouvrir (celui qu'ouvrait `?marker=` ou `?annotation=`
    # au retour de la redirection). `notice` : le message du toast, le même que
    # le flash d'hier.
    def canvas_created(recording, redirect:, notice:, url: nil, status: :found)
      respond_to do |format|
        format.json { render json: { id: recording.id, url: url, notice: notice }.compact, status: :created }
        format.html { redirect_to redirect, status: status, notice: notice }
      end
    end

    # Le refus d'une création : le même message que l'alerte d'hier, rendu au
    # client JSON qui l'affiche sans quitter le plan.
    def canvas_refused(redirect:, alert:, status: :found)
      respond_to do |format|
        format.json { render json: { error: alert }, status: :unprocessable_content }
        format.html { redirect_to redirect, status: status, alert: alert }
      end
    end
  end
end
