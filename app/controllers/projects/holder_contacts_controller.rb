module Projects
  # #1179 (ISC-1124→1128) — LA FICHE DU PORTEUR, ÉDITABLE SANS LA LENTILLE CONTACTS.
  #
  # Michael, le 2026-09-09 : « au clic je veux voir la fiche du contact en détail
  # et pouvoir la mettre à jour, même si je n'ai pas accès à la lentille
  # Contacts. » C'est la règle du hub posée le 2026-09-01 (#1016, ISC-852) —
  # **ce qu'on doit faire dans sa fonction se fait par appartenance au projet,
  # sans grant de lentille** — appliquée une fois de plus : un designer qui voit
  # une faute de frappe dans le mail de son porteur la corrige d'où il travaille.
  # Le précédent est `Participants::ContactsController`, cloné ici ; la seule
  # différence voulue est le PÉRIMÈTRE des champs (décision Michael du
  # 2026-09-09 : tous les champs de la fiche, pas les seules coordonnées).
  #
  # L'ACCÈS TIENT À UNE SEULE CHOSE : le contact modifiable est celui du PORTEUR
  # résolu DEPUIS `@design` (`@design.project_holders.find(...)`), jamais un
  # `contact_id` porté par la requête. `DesignBaseController` a déjà répondu 404
  # à qui n'est pas membre d'un projet `invite_only` et à qui vient d'un autre
  # hub — le contact n'est jamais atteint. Le porteur d'un AUTRE projet tombe sur
  # le même 404, par le `find` scopé.
  #
  # Ce qui N'EST PAS ouvert ici, et ne le sera pas : fusionner, supprimer,
  # prendre l'identité. Ces trois gestes restent à Contacto et à Adminland —
  # c'est d'ailleurs pourquoi la fiche de la modale est une vue NEUVE et non
  # `contacts/_detail`, qui les offre et dont les `crm_*_path` se résolvent
  # depuis `Current.interface`.
  class HolderContactsController < DesignBaseController
    include ContactAttributesWritable

    before_action :set_holder

    def show
    end

    def edit
      @organisations = linkable_organisations
    end

    def update
      # ISC-1127 — un Lecteur de la conception VOIT la fiche et ne l'enregistre
      # pas. La garde est celle du rôle, partagée avec tous les gestes de l'outil.
      return unless ensure_editor!(@design.id)

      @contact.assign_attributes(contact_params)

      if @contact.save
        sync_associations!(@contact)
        @contact.record_update_event!(actor: Current.user, source: "conceptio.holder")
        rendre_la_fiche_et_la_carte
      else
        @organisations = linkable_organisations
        render :edit, status: :unprocessable_content
      end
    end

    private

    def set_holder
      @holder  = @design.project_holders.find(params[:holder_id])
      @contact = @holder.contact
    end

    # ISC-1128 — la trace de spine vit au modèle (`Contact#record_update_event!`).

    # La carte ET la fiche se rafraîchissent sans recharger la page : la carte
    # parce que c'est elle qu'on regardait, la fiche parce que la modale reste
    # ouverte sur la valeur corrigée. Le repli HTML (sans JS, ou en cas de
    # navigation directe) rentre sur la page de l'outil — on travaillait dans le
    # projet, pas dans une lentille.
    def rendre_la_fiche_et_la_carte
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to project_conception_path(@design), status: :see_other }
      end
    end
  end
end
