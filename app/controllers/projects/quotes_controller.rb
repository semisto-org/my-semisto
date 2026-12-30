module Projects
  # 7b.4-V1.x T3 (ISC-520→522, D7) — le module devis. Un devis est un recordable
  # du projet design ; ses lignes sont ses enfants de spine. La conception chiffre
  # et fait signer ; Administratio facture et encaisse (le devis accepté y dépose
  # une recette, une seule fois).
  #
  # Epic #1014 (ISC-847, Phase 3) — déplacé de `Conceptio::QuotesController` sous
  # le projet : l'écran rend dans le shell PROJECTO, sous-page de l'outil
  # « Conception », et sa garde est l'appartenance au projet
  # (`Projects::DesignBaseController`) et non plus le grant de la lentille.
  # #1052 avait déjà fait tomber le grant sans déplacer la route ; ici la route
  # suit — un designer ne change plus de shell entre l'équipe du projet et le
  # devis de son chantier.
  class QuotesController < DesignBaseController
    def index
      # ISC-925 (#1050) — le fil remonte à la page de l'outil « Conception ».
      @concept = conception_recording(@design)
      @quotes = quote_recordings.sort_by { |r| [ -r.recordable.version, -r.id ] }
    end

    def show
      # ISC-925 (#1050) — le fil remonte à la page de l'outil « Conception ».
      @concept = conception_recording(@design)
      @recording = quote_recordings.find { |r| r.id == params[:id].to_i }
      raise ActiveRecord::RecordNotFound unless @recording
      @quote = @recording.recordable
    end

    # ISC-521 — le devis proposé DEPUIS la palette : les lignes sont
    # pré-remplies des specimens chiffrés, et restent révisables. Rien n'est
    # écrit tant que le formulaire n'est pas soumis.
    def new
      @proposed_lines = params[:from] == "palette" ? palette_lines : []
      @title = default_title
      # Vague devis — les termes proposés viennent des réglages du hub (réponses
      # 6 et 7) ; ils se figent sur le devis à sa création.
      @validity_days = ConceptioSettings.validity_days(@design.hub)
      @deposit_percent = ConceptioSettings.deposit_percent(@design.hub)
      @valid_until = Date.current + @validity_days
    end

    def create
      return unless ensure_editor!(@design.id)

      quote = Quote.new(version: next_version_for(@design), vat_rate: vat_rate_param(@design),
                        valid_until: params[:valid_until].presence || Date.current + ConceptioSettings.validity_days(@design.hub),
                        deposit_percent: ConceptioSettings.deposit_percent(@design.hub))
      recording = Recording.compose!(bucket: @design, creator: Current.user, recordable: quote,
                                     title: params[:title].presence || default_title(@design))
      compose_lines(@design, recording, submitted_lines)

      redirect_to project_quote_path(@design, recording), status: :see_other
    end

    def update
      return unless ensure_editor!(@design.id)
      recording = @design.recordings.active.where(recordable_type: "Quote").find(params[:id])
      quote = recording.recordable

      case params[:transition]
      when "send"
        unless quote.sendable?
          redirect_to project_quote_path(@design, recording),
                      alert: t("conceptio.quotes.already_accepted_hint"), status: :see_other
          return
        end
        send_to_holder!(recording)
      when "accept"
        # Réponse 2 — l'équipe enregistre un accord reçu ailleurs ; le porteur, lui,
        # accepte depuis sa page. Une seule écriture pour les deux (QuoteAcceptance).
        QuoteAcceptance.call(recording, via: "team", actor: Current.user)
      else
        # Un devis figé ne se réécrit pas — y compris par cette route, que l'écran
        # n'expose plus mais que HTTP laisse atteindre (cf. `Quote#editable?`).
        unless quote.editable?
          redirect_to project_quote_path(@design, recording),
                      alert: t("conceptio.quotes.locked_hint"), status: :see_other
          return
        end
        recording.update!(title: params[:title]) if params[:title].present?
        quote.update_terms!(params.permit(:valid_until, :client_comment, :vat_rate), hub: @design.hub)
      end

      redirect_to project_quote_path(@design, recording), status: :see_other
    end

    # Une nouvelle version : le devis d'origine reste intact (un devis envoyé ne
    # se réécrit pas), ses lignes sont recopiées dans la version suivante.
    def new_version
      return unless ensure_editor!(@design.id)
      source_recording = @design.recordings.active.where(recordable_type: "Quote").find(params[:id])
      # #1160 — le geste vit dans `QuoteVersioning`, que l'API appelle aussi.
      recording = QuoteVersioning.call(source_recording, actor: Current.user)

      redirect_to project_quote_path(@design, recording), status: :see_other
    end

    def destroy
      return unless ensure_editor!(@design.id)
      @design.recordings.active.where(recordable_type: "Quote").find(params[:id]).trash!
      redirect_to project_quotes_path(@design), status: :see_other
    end

    private

    def quote_recordings
      @design.recordings.active.where(recordable_type: "Quote").preload(:recordable).to_a
    end

    def vat_rate_param(design)
      design.hub.vat_rate_options.include?(params[:vat_rate]) ? params[:vat_rate] : "21"
    end

    def next_version_for(design)
      design.recordings.active.where(recordable_type: "Quote").preload(:recordable)
            .map { |r| r.recordable.version }.max.to_i + 1
    end

    def default_title(design = @design) = Quote.default_title(design.name)

    # Les lignes soumises arrivent indexées par position (`lines[0][description]`)
    # : un Hash de Hash, jamais un tableau. On les remet dans l'ordre de saisie.
    def submitted_lines
      raw = params[:lines]
      return [] if raw.blank?
      raw.to_unsafe_h.sort_by { |key, _| key.to_i }.map { |_, line| line.symbolize_keys }
    end

    def compose_lines(design, recording, lines)
      lines.each_with_index do |line, index|
        next if line[:description].blank?
        Recording.compose!(
          bucket: design, creator: Current.user, parent: recording,
          recordable: QuoteLine.new(description: line[:description], quantity: line[:quantity].presence || 1,
                                    unit: line[:unit].presence, unit_price_cents: cents(line[:unit_price]),
                                    position: index),
          title: line[:description]
        )
      end
    end

    def cents(value) = QuoteLine.cents(value)

    # ISC-521 — la palette chiffrée devient des lignes, groupées par strate et
    # dans l'ordre canonique. Les specimens écartés n'y sont pas : on ne chiffre
    # pas ce qu'on a renoncé à planter.
    def palette_lines
      composed = composed_quantities
      items = @design.recordings.active.where(recordable_type: "PaletteItem")
                     .preload(:recordable).map(&:recordable)
                     .reject(&:discarded?)
      retained = items.map { |item| [ item, composed[item.id] || item.quantity.to_i ] }
                     .select { |_item, qty| qty.positive? }
                     .sort_by { |item, _qty| [ PaletteItem::STRATA.index(item.strata) || 99, item.display_name.to_s ] }

      # RÉPONSE 3 — le prix du plant se dérive du lot pépinière (× 1,5) quand le
      # specimen n'en porte pas. Sans ça le devis sortait à 0 € : 3 specimens sur
      # 611 portaient un prix en production, contre 1 386 lots sur 1 386.
      pricing = QuotePricing.new(hub: @design.hub,
                                 availability: NurseryAvailability.for(retained.map(&:first), hub: @design.hub))
      @pricing_coefficient = pricing.coefficient

      retained.map do |item, qty|
        price = pricing.for(item)
        { description: item.quote_description, quantity: qty,
          # « 200 plant » : l'unité s'accorde à la quantité, comme partout
          # ailleurs. Sur un document qui part chez un client, ça se voit.
          unit: I18n.t("conceptio.quotes.unit_plant", count: qty),
          unit_price: (price.cents / 100.0).round(2),
          price_origin: price.origin,
          price_source: price.source_cents }
      end
    end

    # LA QUANTITÉ MAÎTRE EST CELLE DE LA COMPOSITION, pas celle de la palette.
    #
    # Le devis proposait `palette_items.quantity` — le champ que le designer
    # remplit à la main quand il repère une espèce, avant de savoir combien il en
    # plantera. Sur le jardin de démonstration, le plan compose 300 cassissiers
    # et 90 consoudes ; le devis en proposait 12 et 30. Un devis parti comme ça
    # chiffre le quart d'un chantier.
    #
    # La composition fait foi partout ailleurs dans l'outil (vue Quantités,
    # onglet Patches, liste de plantation, alertes de densité) : elle fait foi
    # ici aussi. La quantité de palette ne sert plus que de repli, pour un
    # specimen retenu mais pas encore posé sur le plan.
    #
    # F1 (2026-08-13) — « ce que le plan prévoit » inclut désormais les SUJETS
    # ISOLÉS (`PlantedQuantities`) : un devis qui oublierait les six arbres posés
    # hors patch chiffrerait moins que le chantier, exactement le défaut que la
    # note ci-dessus décrit.
    def composed_quantities
      PlantedQuantities.for(@design).totals_by_item.reject { |_id, qty| qty.zero? }
    end

    # RÉPONSE 1 — « Ce qui part au porteur : un courriel avec un lien vers sa
    # page. » Le geste « Envoyer » envoie donc vraiment : le devis passe à
    # `sent`, et le porteur principal reçoit son courriel.
    #
    # Sans porteur, le geste reste possible (le designer peut remettre le devis
    # de la main à la main) mais il ne PRÉTEND pas avoir écrit à quelqu'un : le
    # message le dit, et la page de l'outil offre le lien pour en ajouter un.
    #
    # #1160 — L'ÉCRITURE a déménagé dans `QuoteDispatch`, que l'API appelle
    # aussi : ce qui reste ici est le MESSAGE de l'écran, qui lui est propre.
    def send_to_holder!(recording)
      holder = QuoteDispatch.call(recording, actor: Current.user)
      if holder
        flash[:notice] = t("conceptio.quotes.sent_to", name: holder.contact.display_name, email: holder.contact.email)
      else
        flash[:alert] = t("conceptio.quotes.no_holder_hint")
      end
    end
  end
end
