module Api
  module V1
    # v2 : les Ventes du comptoir en React (`/app/administration/sales`) : la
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
    class MyAdministrationSalesController < Administratio::BaseController
      include ::Administratio::ScreenV2

      # La liste blanche de la v1 (`SalesController::INLINE_FIELDS`).
      FIELDS = %w[sold_at payment_method note].freeze
      INTEGER = /\A\d+\z/

      def index
        year = requested_fiscal_year
        structure = requested_structure
        view = ::Administratio::SalesView.new(hub: current_hub, user: Current.user, structure: structure, year: year)
        render json: { administration_sales: framed(structure, year).merge(view.as_json) }
      end

      def show
        render json: { sale: record_sheet(find) }
      end

      # Ce que la saisie et la correction proposent : les produits actifs (prix
      # TTC et taux figés à la vente), les taux du hub, les moyens de paiement.
      def form
        products = current_hub.shop_products.active.ordered.map do |p|
          { id: p.id, name: p.name, price_cents: p.price_cents.to_i, price: ::Administratio::ExpensesView.input(p.price_cents.to_i),
            rate: p.vat_rate.to_s, rate_label: ::Administratio::ProductsView::H.vat_rate_label(p.vat_rate), stock: p.stock_quantity.to_i }
        end
        render json: { form: {
          products: products,
          rate: ::Administratio::ProductsView.options(current_hub)[:rate],
          default_rate: current_hub.default_vat_rate.to_s,
          payments: ::Administratio::SalesView.payments,
          date: Date.current.iso8601
        } }
      end

      # La saisie de la v1 : des produits et leurs quantités (le reste est figé
      # depuis le produit), la date, le paiement, l'acheteur et la note.
      def create
        sale = current_hub.shop_sales.new(sale_params(creation: true))
        return quantity_refusal(sale) unless readable_quantities?
        sale.save!
        render json: { sale: record_sheet(sale.reload) }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      # La correction de la v1 : lignes (libellé, prix TTC, quantité, taux,
      # ajoutées ou retirées), date, paiement, acheteur, note.
      def update
        sale = find
        return quantity_refusal(sale) unless readable_quantities?
        sale.update!(sale_params(creation: false))
        render json: { sale: record_sheet(sale.reload) }
      rescue ActiveRecord::RecordInvalid => e
        record_refusal(e.record)
      end

      # Supprimer la vente supprime ses recettes (avec motif au journal) et rend
      # le stock ; refusé dans un exercice clôturé ou si une recette est rapprochée.
      def destroy
        sale = find
        return lock_refusal(sale) if sale.fiscal_locked?
        return head(:no_content) if sale.destroy
        render_error("undeletable", :unprocessable_content, messages: sale.errors.full_messages.uniq)
      end

      # UNE cellule : la date, le paiement ou la note (v1 `field`). Exercice
      # clôturé : refusé ; une note sur plusieurs lignes se corrige dans le tiroir.
      def field
        sale = find
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless FIELDS.include?(field)
        return lock_refusal(sale, field: field) if sale.fiscal_locked?
        if field == "note" && sale.note.to_s.include?("\n")
          return render_error("invalid", :unprocessable_content, field: field, messages: [ I18n.t("administratio.sales.tableau.note_fiche") ])
        end
        value = params[:value].to_s.strip
        if field == "sold_at"
          value = (Date.iso8601(value) rescue nil)
          if value.nil?
            sale.errors.add(:sold_at, :invalid)
            raise ActiveRecord::RecordInvalid, sale
          end
        end
        sale.update!(field => value)
        render json: { row: ::Administratio::SalesView.single_row(sale.reload) }
      rescue ActiveRecord::RecordInvalid => e
        cell_refusal(e.record, field)
      end

      private

      def find = current_hub.shop_sales.find(params[:id])
      def record_sheet(sale) = ::Administratio::SaleRecord.new(sale).as_json

      # L'acheteur est l'un OU l'autre (v1 `without_label_if_contact`) :
      # `purchaser` « comptoir » efface le contact, « contact » le nom libre.
      def sale_params(creation:)
        rows = creation ? %i[shop_product_id quantity] : %i[id shop_product_id product_name quantity unit_price_euros vat_rate _destroy]
        attrs = params.permit(:sold_at, :payment_method, :customer_label, :contact_id, :note, items_attributes: rows).to_h
        current_hub.contacts.find(attrs["contact_id"]) if attrs["contact_id"].present?
        attrs["items_attributes"] = rows_of(attrs["items_attributes"]) if attrs.key?("items_attributes")
        attrs["items_attributes"].to_a.each do |l|
          current_hub.shop_products.find(l["shop_product_id"]) if l["shop_product_id"].present?
        end
        if params[:purchaser] == "comptoir"
          attrs["contact_id"] = nil
        elsif params[:purchaser] == "contact" || attrs["contact_id"].present?
          attrs["customer_label"] = nil
        end
        attrs
      end

      # Une quantité se tape en nombre entier : « 1,5 » ou « deux » sont refusés,
      # jamais lus 1 ni ignorés.
      def readable_quantities?
        rows_of(params.permit(items_attributes: %i[quantity _destroy]).to_h["items_attributes"]).all? do |l|
          l["_destroy"].to_s == "true" || l["_destroy"].to_s == "1" || l["quantity"].blank? || l["quantity"].to_s.strip.match?(INTEGER)
        end
      end

      # Les lignes arrivent en liste ou, d'un formulaire, en hash indexé
      # ({"0" => {...}}) : les deux se lisent pareil.
      def rows_of(rows)
        rows = rows.values if rows.is_a?(Hash)
        Array(rows).select { |l| l.is_a?(Hash) }
      end

      def quantity_refusal(sale)
        sale.errors.add(:base, I18n.t("administratif.comptoir.quantite_illisible"))
        render_error("invalid", :unprocessable_content, messages: sale.errors.full_messages, fields: { "quantity" => [ I18n.t("administratif.comptoir.quantite_illisible") ] })
      end

      def lock_refusal(sale, field: nil)
        year = sale.closed_fiscal_year
        render_error("fiscal_year_closed", :unprocessable_content, field: field,
                     messages: [ I18n.t("activerecord.errors.messages.fiscal_year_closed", label: year.label, structure: year.structure.name) ])
      end

      def cell_refusal(sale, field)
        lock = (sale.errors.details[:base].map { |d| d[:error] } & self.class::FISCAL_YEAR_LOCKS).any?
        own = sale.errors.messages_for(field.to_sym)
        message = own.empty? ? sale.errors.full_messages.to_sentence : "#{I18n.t("administratio.sales.tableau.colonnes.#{field}")} : #{own.to_sentence}"
        render_error(lock ? "fiscal_year_closed" : "invalid", :unprocessable_content, field: field, messages: [ message ])
      end
    end
  end
end
