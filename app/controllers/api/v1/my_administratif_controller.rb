module Api
  module V1
    # v2 : l'Administratif en React (`/app/administration`), dans le hub courant.
    #
    # La garde est celle de la lentille v1 (`Administratio::BaseController`,
    # `InterfaceController` → `User#granted?("administratio")`) : le scope
    # `administratio` d'`Api::V1::Administratio::BaseController`, soit le jeton ∩
    # le grant réel de la personne DANS ce hub, relu à chaque requête. Sans lui :
    # 403 `insufficient_scope`, et l'écran n'offre pas l'entrée.
    class MyAdministratifController < Administratio::BaseController
      include ::Administratio::EcranV2

      # La fiche de facturation (destination Peppol / e-mail d'une facture) se
      # corrige par l'écran seulement, et jamais en prise d'identité.
      before_action :exiger_ecran!, only: :modifier_fournisseur
      before_action :refuser_prise_d_identite!, only: :modifier_fournisseur

      # Chaque n° valable part au registre (VIES, Recommand) : au-delà de 30
      # recherches par minute et par personne, c'est un script, pas une frappe.
      rate_limit to: 30, within: 1.minute, only: :registre_tva, store: VatLookup::Cadence, name: "tva",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests) }

      # GET /my/administration/vat-registry?number=… : `VatLookupsController#show`
      # lu avec la seule lentille administratio (la fiche client d'une facture
      # n'ouvre pas la lentille Contacts). Même réponse que
      # `/my/academy/contacts/vat` : VIES pour le nom et l'adresse du siège,
      # Recommand pour Peppol. Données publiques, en lecture seule, mises en
      # cache une journée (`VatLookup`) ; rien du hub n'y entre. Un numéro mal
      # formé est un 422 `invalid_vat_number`.
      def registre_tva
        data = VatLookup.call(params[:number])
        return render_error("invalid_vat_number", :unprocessable_content) unless data

        render json: { vat_lookup: data }
      end

      # L'accueil : indicateurs, argent en suspens, « À traiter », échéances,
      # pièces récentes, et la coquille (barre, structures, exercices).
      def accueil
        vue = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure_demandee,
                                              annee: exercice_demande, periode_cle: params[:period])
        render json: { administratif_accueil: vue.as_json }
      end

      # Les dépenses : la liste filtrée (paramètres de l'écran v1), ses comptes,
      # ses totaux, les colonnes de la personne, et la coquille.
      def depenses
        annee = exercice_demande
        structure = structure_demandee
        liste = ::Administratio::DepensesVue.new(hub: current_hub, user: Current.user, structure: structure, annee: annee, params: params)
        render json: { administratif_depenses: cadre(structure, annee).merge(liste.as_json) }
      end

      # Les frais kilométriques : les notes que la personne voit sur l'exercice,
      # les onglets de statut, les colonnes de la personne, et la coquille. La
      # fiche et les gestes passent par /administratio/mileage_claims (#72).
      def frais_km
        accueil = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure_demandee, annee: exercice_demande)
        liste = ::Administratio::FraisKmVue.new(hub: current_hub, user: Current.user, periode: accueil.exercice_periode, params: params)
        render json: { administratif_frais_km: accueil.cadre.merge(liste.as_json) }
      end

      # La fiche d'une dépense de ce hub (404 sinon), pour le tiroir.
      def depense
        expense = current_hub.expenses.includes(:poles, :lines, :supplier_contact, :structure).find(params[:id])
        render json: { depense: ::Administratio::DepenseFiche.new(expense).as_json }
      end

      # Les fournisseurs : le répertoire filtré (paramètres de l'écran v1), ses
      # totaux, les colonnes de la personne, et la coquille. La période est
      # l'exercice choisi (celui de la structure s'il a le sien).
      def fournisseurs
        accueil = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure_demandee, annee: exercice_demande)
        liste = ::Administratio::FournisseursVue.new(hub: current_hub, user: Current.user, structure: accueil.structure,
                                                    periode: accueil.exercice_periode, params: params)
        render json: { administratif_fournisseurs: accueil.cadre.merge(liste.as_json) }
      end

      # La fiche d'un fournisseur pour le tiroir : un contact du hub (404 sinon)…
      def fournisseur
        fiche_fournisseur(contact: current_hub.contacts.find(params[:id]))
      end

      # …ou un nom tapé ; un nom qui désigne un seul contact rend sa fiche.
      def fournisseur_par_nom
        nom = params[:name].to_s.squish
        return render_error("name_required", :unprocessable_content) if nom.blank?
        contact = AdministratioFournisseur.contact_au_nom(current_hub, nom)
        contact ? fiche_fournisseur(contact: contact) : fiche_fournisseur(nom: nom)
      end

      # Modifier la fiche de facturation d'un contact du hub (404 sinon), comme
      # la v1 (`Administratio::SuppliersController#update` et la cellule
      # `champ`) : seuls les champs de la fiche de facturation
      # (`InvoiceBuyersController::FIELDS`) s'écrivent, un autre est ignoré ;
      # mêmes validations et même normalisation du n° de TVA. Un contact ne
      # porte pas de date de pièce : aucun exercice ne le verrouille. Rend la
      # fiche du tiroir ; refusé, 422 `invalid` avec les messages par champ.
      def modifier_fournisseur
        contact = current_hub.contacts.find(params[:id])
        attrs = params.require(:contact).permit(*::Administratio::SuppliersController::CHAMPS_CONTACT).to_h
        attrs.transform_values! { |v| v.is_a?(String) ? v.strip : v }
        contact.update!(attrs)
        fiche_fournisseur(contact: contact)
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      # Le formulaire du tiroir : les valeurs de la pièce (`id` : Modifier ;
      # `dupliquer` : sa copie ; rien : une pièce neuve) et les listes proposées,
      # que les cellules éditables du tableau reprennent aussi.
      def formulaire_depense
        expense = current_hub.expenses.find(params[:id]) if params[:id].present?
        source = current_hub.expenses.find(params[:duplicate]) if params[:duplicate].present?
        # `from_transaction` : une pièce neuve préremplie d'un mouvement du hub (un mouvement d'ailleurs est ignoré).
        # Un mouvement que l'écran ne rapprocherait pas est refusé (422 nommé), pas prérempli.
        mouvement, refuse = mouvement_a_preremplir("out") unless expense || source
        return if refuse
        render json: { formulaire: ::Administratio::DepenseFormulaire.new(hub: current_hub, expense: expense, source: source, transaction: mouvement).as_json }
      end

      # Nouvelle dépense, ou copie d'une autre : les champs du formulaire v1
      # (`amount_euros` saisi HT ou TTC selon `vat_included`), les justificatifs
      # en multipart (`documents[]`) ou par `signed_id`.
      def creer_depense
        documents = piece_documents_param
        expense = current_hub.expenses.new(depense_params)
        documents.each { |file| expense.documents.attach(file) }
        expense.save!
        render json: { depense: fiche(expense) }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      def modifier_depense
        expense = current_hub.expenses.find(params[:id])
        documents = piece_documents_param
        expense.update!(depense_params(expense))
        documents.each { |file| expense.documents.attach(file) }
        render json: { depense: fiche(expense.reload) }
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      # Même garde que la v1 : refusée si la pièce est rapprochée, motif
      # (`reason`) exigé si elle est numérotée, refusée dans un exercice clôturé.
      def supprimer_depense
        expense = current_hub.expenses.find(params[:id])
        expense.deletion_reason = params[:reason]
        expense.destroy!
        head :no_content
      rescue ActiveRecord::RecordNotDestroyed => e
        render_undeletable(e.record)
      end

      # Retirer UN justificatif : il quitte la pièce, le fichier reste conservé
      # et lisible depuis le journal.
      def retirer_justificatif
        expense = current_hub.expenses.find(params[:id])
        expense.remove_document!(params[:attachment_id])
        render json: { depense: fiche(expense.reload) }
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      # L'édition en ligne d'UNE cellule (v1 `PATCH /administratio/expenses/:id/champ`) :
      # la même liste blanche, le même geste (`Administratio::ChampDePiece`).
      # Rend la rangée à jour ; refusée, 422 avec le message du champ.
      def champ_depense
        expense = current_hub.expenses.find(params[:id])
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless CHAMPS_DEPENSE.include?(field)
        ::Administratio::ChampDePiece.new(expense, hub: current_hub).appliquer!(field, params[:value])
        render json: { ligne: ::Administratio::DepensesVue.ligne_seule(expense.reload) }
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record, field: field)
      end

      # La Caisse (v1 `Administratio::CaisseController#show`) : UNE structure à la
      # fois (celle demandée, sinon la structure par défaut du hub ; jamais
      # « toutes »), sa caisse créée à la demande comme en v1, le solde sur
      # toutes les dates, les mouvements de l'exercice. La saisie, la cellule et
      # la suppression passent par `/administratio/transactions`.
      def caisse
        structure = structure_demandee || ::Structure.default_for(current_hub)
        accueil = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure, annee: exercice_demande)
        vue = ::Administratio::CaisseVue.new(hub: current_hub, user: Current.user, structure: structure, periode: accueil.exercice_periode)
        render json: { administratif_caisse: accueil.cadre.merge(vue.as_json) }
      end

      # Les colonnes d'un tableau, choisies par personne (comme
      # `Administratio::TableColumnsController`) : PATCH order[] et hidden[],
      # DELETE pour revenir aux colonnes par défaut.
      def colonnes
        table = params[:table].to_s
        return render_error("not_found", :not_found) unless ::Administratio::TableColumns::TABLES.key?(table)
        colonnes =
          if request.delete?
            ::Administratio::TableColumns.reset!(Current.user, table)
            ::Administratio::TableColumns.new(table)
          else
            ::Administratio::TableColumns.save!(Current.user, table, order: Array(params[:order]).map(&:to_s), hidden: Array(params[:hidden]).map(&:to_s))
          end
        render json: { colonnes: ::Administratio::DepensesVue.colonnes_json(colonnes, table) }
      end

      private

      def exiger_ecran! = require_screen!

      def refuser_prise_d_identite!
        return if performed? || Current.impersonation.nil?
        render_error("impersonation_refused", :forbidden, message: I18n.t("administratio.sales_invoices.impersonation_refused"))
      end

      # La liste blanche de la v1 (`Administratio::ExpensesController#champs_en_ligne`).
      CHAMPS_DEPENSE = %w[category status payment_date pole_ids supplier_contact_id invoice_date name
                          amount_excl_vat total_incl_vat vat_rate project_id payment_type].freeze

      def fiche(expense) = ::Administratio::DepenseFiche.new(expense).as_json

      # Les champs du formulaire v1 (`Administratio::ExpensesController#expense_params`).
      # Un identifiant d'un autre hub ne s'accroche à rien : 404.
      def depense_params(expense = nil)
        attrs = params.permit(
          :name, :supplier, :supplier_contact_id, :structure_id, :amount_euros, :vat_included, :vat_rate,
          :billing_zone, :expense_type, :category, :status, :payment_type,
          :invoice_date, :payment_date, :reimbursed, :eu_vat_rate, :supply_nature, :notes, :notes_html,
          pole_ids: [],
          lines_attributes: %i[id label amount_euros vat_rate _destroy],
          allocations_attributes: %i[id project_id amount_euros note budget_line_id budget_line_settled _destroy]
        ).to_h
        current_hub.contacts.find(attrs["supplier_contact_id"]) if attrs["supplier_contact_id"].present?
        current_hub.structures.find(attrs["structure_id"]) if attrs["structure_id"].present?
        attrs["pole_ids"] = current_hub.poles.where(id: attrs["pole_ids"].compact_blank).pluck(:id) if attrs.key?("pole_ids")
        notes_en_html!(attrs, expense)
        attrs
      end

      def fiche_fournisseur(contact: nil, nom: nil)
        accueil = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure_demandee, annee: exercice_demande)
        f = AdministratioFournisseur.new(current_hub, contact: contact, nom: nom, structure: accueil.structure,
                                         annee: accueil.annee, periode: accueil.exercice_periode)
        render json: { fournisseur: ::Administratio::FournisseurFiche.new(f).as_json }
      end
    end
  end
end
