module Api
  module V1
    # v2 : les Ventes du comptoir en React (`/app/administratif/ventes`) : la
    # liste de l'exercice, la fiche (articles, TVA par taux, recettes générées),
    # la saisie d'une vente (produits et quantités), sa correction et sa
    # suppression depuis le tiroir, et l'édition d'une cellule (date, paiement,
    # note). Le jumeau de l'écran v1 `Administratio::SalesController`.
    #
    # La comptabilité reste celle du modèle (`Shop::Sale`) : une vente génère
    # une recette par taux de TVA (TTC exact au cent), décrémente le stock et,
    # en espèces, crédite la caisse ; corrigée, tout suit. Un exercice clôturé
    # fige la vente (422 `fiscal_year_closed`), une recette rapprochée garde son
    # montant, son taux et son moyen de paiement.
    #
    # Même garde que la lentille v1 : le scope `administratio`. Tout se cherche
    # dans le hub courant : une vente, un produit ou un contact d'un autre hub
    # est un 404.
    class MyAdministratifVentesController < Administratio::BaseController
      include ::Administratio::EcranV2

      # La liste blanche de la v1 (`SalesController::CHAMPS_EN_LIGNE`).
      CHAMPS = %w[sold_at payment_method note].freeze
      ENTIER = /\A\d+\z/

      def index
        annee = exercice_demande
        structure = structure_demandee
        vue = ::Administratio::VentesVue.new(hub: current_hub, user: Current.user, structure: structure, annee: annee)
        render json: { administratif_ventes: cadre(structure, annee).merge(vue.as_json) }
      end

      def show
        render json: { vente: fiche(trouver) }
      end

      # Ce que la saisie et la correction proposent : les produits actifs (prix
      # TTC et taux figés à la vente), les taux du hub, les moyens de paiement.
      def formulaire
        produits = current_hub.shop_products.active.ordered.map do |p|
          { id: p.id, nom: p.name, prix_cents: p.price_cents.to_i, prix: ::Administratio::DepensesVue.saisie(p.price_cents.to_i),
            taux: p.vat_rate.to_s, taux_libelle: ::Administratio::ProduitsVue::H.vat_rate_label(p.vat_rate), stock: p.stock_quantity.to_i }
        end
        render json: { formulaire: {
          produits: produits,
          taux: ::Administratio::ProduitsVue.options(current_hub)[:taux],
          taux_defaut: current_hub.default_vat_rate.to_s,
          paiements: ::Administratio::VentesVue.paiements,
          date: Date.current.iso8601
        } }
      end

      # La saisie de la v1 : des produits et leurs quantités (le reste est figé
      # depuis le produit), la date, le paiement, l'acheteur et la note.
      def create
        sale = current_hub.shop_sales.new(vente_params(creation: true))
        return refus_quantites(sale) unless quantites_lisibles?
        sale.save!
        render json: { vente: fiche(sale.reload) }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      # La correction de la v1 : lignes (libellé, prix TTC, quantité, taux,
      # ajoutées ou retirées), date, paiement, acheteur, note.
      def update
        sale = trouver
        return refus_quantites(sale) unless quantites_lisibles?
        sale.update!(vente_params(creation: false))
        render json: { vente: fiche(sale.reload) }
      rescue ActiveRecord::RecordInvalid => e
        refus_piece(e.record)
      end

      # Supprimer la vente supprime ses recettes (avec motif au journal) et rend
      # le stock ; refusé dans un exercice clôturé ou si une recette est rapprochée.
      def destroy
        sale = trouver
        return refus_verrou(sale) if sale.fiscal_locked?
        return head(:no_content) if sale.destroy
        render_error("undeletable", :unprocessable_content, messages: sale.errors.full_messages.uniq)
      end

      # UNE cellule : la date, le paiement ou la note (v1 `champ`). Exercice
      # clôturé : refusé ; une note sur plusieurs lignes se corrige dans le tiroir.
      def champ
        sale = trouver
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless CHAMPS.include?(field)
        return refus_verrou(sale, field: field) if sale.fiscal_locked?
        if field == "note" && sale.note.to_s.include?("\n")
          return render_error("invalid", :unprocessable_content, field: field, messages: [ I18n.t("administratio.sales.tableau.note_fiche") ])
        end
        valeur = params[:value].to_s.strip
        if field == "sold_at"
          valeur = (Date.iso8601(valeur) rescue nil)
          if valeur.nil?
            sale.errors.add(:sold_at, :invalid)
            raise ActiveRecord::RecordInvalid, sale
          end
        end
        sale.update!(field => valeur)
        render json: { ligne: ::Administratio::VentesVue.ligne_seule(sale.reload) }
      rescue ActiveRecord::RecordInvalid => e
        refus_cellule(e.record, field)
      end

      private

      def trouver = current_hub.shop_sales.find(params[:id])
      def fiche(sale) = ::Administratio::VenteFiche.new(sale).as_json

      # L'acheteur est l'un OU l'autre (v1 `without_label_if_contact`) :
      # `acheteur` « comptoir » efface le contact, « contact » le nom libre.
      def vente_params(creation:)
        lignes = creation ? %i[shop_product_id quantity] : %i[id shop_product_id product_name quantity unit_price_euros vat_rate _destroy]
        attrs = params.permit(:sold_at, :payment_method, :customer_label, :contact_id, :note, items_attributes: lignes).to_h
        current_hub.contacts.find(attrs["contact_id"]) if attrs["contact_id"].present?
        attrs["items_attributes"] = lignes_de(attrs["items_attributes"]) if attrs.key?("items_attributes")
        attrs["items_attributes"].to_a.each do |l|
          current_hub.shop_products.find(l["shop_product_id"]) if l["shop_product_id"].present?
        end
        if params[:acheteur] == "comptoir"
          attrs["contact_id"] = nil
        elsif params[:acheteur] == "contact" || attrs["contact_id"].present?
          attrs["customer_label"] = nil
        end
        attrs
      end

      # Une quantité se tape en nombre entier : « 1,5 » ou « deux » sont refusés,
      # jamais lus 1 ni ignorés.
      def quantites_lisibles?
        lignes_de(params.permit(items_attributes: %i[quantity _destroy]).to_h["items_attributes"]).all? do |l|
          l["_destroy"].to_s == "true" || l["_destroy"].to_s == "1" || l["quantity"].blank? || l["quantity"].to_s.strip.match?(ENTIER)
        end
      end

      # Les lignes arrivent en liste ou, d'un formulaire, en hash indexé
      # ({"0" => {...}}) : les deux se lisent pareil.
      def lignes_de(lignes)
        lignes = lignes.values if lignes.is_a?(Hash)
        Array(lignes).select { |l| l.is_a?(Hash) }
      end

      def refus_quantites(sale)
        sale.errors.add(:base, I18n.t("administratif.comptoir.quantite_illisible"))
        render_error("invalid", :unprocessable_content, messages: sale.errors.full_messages, champs: { "quantity" => [ I18n.t("administratif.comptoir.quantite_illisible") ] })
      end

      def refus_verrou(sale, field: nil)
        year = sale.closed_fiscal_year
        render_error("fiscal_year_closed", :unprocessable_content, field: field,
                     messages: [ I18n.t("activerecord.errors.messages.fiscal_year_closed", label: year.label, structure: year.structure.name) ])
      end

      def refus_cellule(sale, field)
        verrou = (sale.errors.details[:base].map { |d| d[:error] } & self.class::VERROUS_EXERCICE).any?
        propres = sale.errors.messages_for(field.to_sym)
        message = propres.empty? ? sale.errors.full_messages.to_sentence : "#{I18n.t("administratio.sales.tableau.colonnes.#{field}")} : #{propres.to_sentence}"
        render_error(verrou ? "fiscal_year_closed" : "invalid", :unprocessable_content, field: field, messages: [ message ])
      end
    end
  end
end
