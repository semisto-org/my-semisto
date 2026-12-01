module Projects
  # ISC-931 (#1051, phase 2) — POSER ET RETIRER « CE QUE MONTRE CETTE PHOTO ».
  #
  # Deux gestes, et rien de plus. Le contrôleur ne porte AUCUNE règle : ce qu'un
  # rattachement a le droit d'être (un sujet rattachable, du même projet, pas
  # deux fois le même) est tenu par la spine — l'API polymorphe compose par le
  # même chemin, et une règle recopiée ici serait une règle qu'elle contourne.
  #
  # Ce qui vit ici, en revanche, c'est la PORTE. Elle est celle de tous les
  # écrans de l'outil « Conception » d'un projet (`DesignBaseController`) :
  #
  #   · « ce design existe-t-il pour toi ? » → `Project.design_coordination_for`,
  #     sinon **404**, sur toute surface. Un projet d'un autre hub n'existe pas.
  #   · « as-tu le droit d'écrire ? » → `ensure_editor!`, qui refuse un lecteur
  #     (403 en JSON, 303 + message en HTML). Rattacher est une ÉCRITURE : lire
  #     l'album d'un chantier dont on n'est pas membre reste ouvert, y poser
  #     quelque chose ne l'est pas.
  #
  # Le retrait est une MISE À LA CORBEILLE, pas une destruction — c'est l'un des
  # trois sous-systèmes que le rattachement hérite de la spine. Un rattachement
  # posé sur la mauvaise photo se retire, se retrouve dans la corbeille du
  # projet, et se restaure.
  class WorksitePhotoLinksController < DesignBaseController
    def create
      return unless ensure_editor!(@design.id)

      concept = concept_recording!
      # ON RÉSOUT LARGE, ON REFUSE AU MODÈLE (#1170, ISC-1071). Borner cette
      # recherche à `@design` aurait « marché » — un sujet d'un autre chantier
      # serait tombé en 404 — mais le refus serait venu d'un scope de contrôleur,
      # pas de la règle. L'API polymorphe, elle, ne passe pas par ici : la seule
      # garde qui vaille est celle de la spine, et on la laisse parler. Le hub
      # borne quand même la résolution : un recording d'un autre hub n'existe pas.
      subject = Recording.in_hub(current_hub).active.find(params.require(:subject_recording_id))
      link = WorksitePhotoLink.new(asset_id: params.require(:asset_id).to_s,
                                   subject_recording: subject)
      recording = Recording.compose!(bucket: @design, creator: Current.user, parent: concept,
                                     recordable: link, title: link.recording_title)
      recording.record_event!(actor: Current.user, action: "created")

      redirect_back_to_album(notice: t("conceptio.worksite.links.flash_linked", subject: link.subject_label))
    rescue ActiveRecord::RecordInvalid => e
      # Les trois refus de la spine parlent français : on rend LE message du
      # modèle plutôt qu'un « impossible » générique, sans quoi « ce plant est
      # dans un autre projet » et « cette photo y est déjà » seraient
      # indiscernables à l'écran.
      redirect_back_to_album(alert: e.record.errors.full_messages.first)
    end

    def destroy
      return unless ensure_editor!(@design.id)

      recording = @design.recordings.active.where(recordable_type: "WorksitePhotoLink").find(params[:id])
      sujet = recording.recordable.subject_label
      recording.trash!
      recording.record_event!(actor: Current.user, action: "trashed")

      redirect_back_to_album(notice: t("conceptio.worksite.links.flash_unlinked", subject: sujet))
    end

    private

    # Le rattachement est un enfant de la SCÈNE, comme le marqueur et l'élément
    # de calque qu'il désigne : c'est la scène qui porte l'album, donc c'est sous
    # elle que se range ce qu'on dit de ses photos. Sans parent, le lien
    # existerait dans la corbeille et la recherche sans qu'aucun fil d'Ariane ne
    # sache d'où il vient (même défaut que `version_under_concept`).
    def concept_recording!
      conception_recording(@design) || raise(ActiveRecord::RecordNotFound)
    end

    # On revient sur la page d'où l'on vient — l'album ou le plan. `redirect_back`
    # avec l'album pour repli : le geste se lance aussi depuis le panneau d'un
    # plant, et y renvoyer vers l'album serait perdre la sélection en cours.
    def redirect_back_to_album(**flash_args)
      redirect_back fallback_location: project_worksite_photos_path(@design),
                    status: :see_other, **flash_args
    end
  end
end
