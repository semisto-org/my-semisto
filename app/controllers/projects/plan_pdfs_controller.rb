module Projects
  # V1.x T10 (ISC-535) — LE PLAN IMPRIMÉ : à l'échelle, avec cartouche. C'est le
  # document qu'on emmène sur le chantier pour planter.
  #
  # Epic #1014 (ISC-847, Phase 3) — extrait de `Projects::ConceptionEditorsController`,
  # qui le portait comme une seconde action. Le document ne partageait avec
  # l'éditeur ni son layout (il n'en a pas), ni son onglet, ni sa moitié d'état :
  # il lit la scène et rend des octets. Le garder chez l'éditeur l'aurait laissé
  # dans la lentille une phase de plus, alors que la phase 3 le déménage — et un
  # contrôleur à une action dit mieux ce qu'il fait que la neuvième méthode d'un
  # contrôleur de 160 lignes. La garde est celle du projet (ISC-844).
  class PlanPdfsController < DesignBaseController
    def show
      concept_recording = concept_recording_for(@design)
      children = concept_recording.children.active.preload(:recordable)
      patches = children.select { |r| r.recordable_type == "Patch" }

      # LE PLAN IMPRIMÉ MONTRAIT DES PARCELLES VIDES.
      #
      # Les marqueurs posés par l'outil de placement (ISC-499) vivent en enfants
      # spine de LEUR PATCH — c'est ce qui rattache un plant à sa ligne de
      # composition. Cette action ne ramassait que les enfants de la SCÈNE, donc
      # uniquement les marqueurs legacy/D15 : sur un jardin composé dans l'outil,
      # le PDF sortait avec ses polygones et pas un plant. C'est le document
      # qu'on emmène sur le chantier pour planter — il doit porter les plants.
      # `palette_item` préchargé : la légende du PDF nomme les espèces plantées
      # — sans elle, les points numérotés ne mènent nulle part sur papier. Le
      # préchargement se fait sur une requête TYPÉE : `children` mélange les
      # recordables, et `palette_item` n'existe pas sur un patch.
      parents = patches.map(&:id) + [ concept_recording.id ]
      markers = Recording.active.where(parent_id: parents, recordable_type: "PlantMarker")
                         .preload(recordable: :palette_item).to_a

      pdf = PlanPdf.new(design: @design, concept: concept_recording.recordable,
                        patch_recordings: patches, marker_recordings: markers)
      unless pdf.available?
        # On renvoie LÀ OÙ L'ON CALIBRE, c'est-à-dire dans l'éditeur : le message
        # dit « le plan n'est pas calé », et la page de l'outil ne sait pas le
        # caler. Depuis la phase 4 (ISC-848), l'éditeur est un écran du projet :
        # le renvoi ne quitte plus le projet pour aller dans une lentille.
        redirect_to project_conception_editor_path(@design), alert: t("conceptio.plan_pdf.uncalibrated"), status: :see_other
        return
      end

      send_data pdf.render, filename: "#{@design.name.parameterize}-plan.pdf",
                type: "application/pdf", disposition: "attachment"
    end

    private

    # La scène du design : la racine de l'outil `plan`, créée au besoin —
    # demander le plan imprimé d'un design qui n'a pas encore de scène doit
    # rendre un plan vide (ou le message « non calibré »), pas une 404.
    def concept_recording_for(design)
      root = design.tools.find_by(kind: "plan")&.root_recording
      root ||= design.install_tool!(kind: "plan", creator: Current.user).root_recording
      raise ActiveRecord::RecordNotFound unless root&.recordable_type == "Concept"
      root
    end
  end
end
