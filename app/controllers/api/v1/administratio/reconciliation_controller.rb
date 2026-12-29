module Api
  module V1
    module Administratio
      # A6 : Administratif › Rapprochement en API, jumeau de l'écran v1
      # (`Administratio::ReconciliationController`, #1580) : les trois vues (à
      # traiter, écartés, rapprochés) et leurs compteurs, les filtres (recherche,
      # compte, sens, mois), et pour la file À TRAITER chaque mouvement avec ses
      # propositions notées par le MÊME moteur (`Transaction::Propositions`),
      # calculées en une passe pour toute la file : aucun appel par ligne. La
      # recherche d'une autre pièce (tous montants) est `search`. Les gestes
      # (rapprocher, défaire, écarter, remettre, payer une note km, encaisser
      # un paiement) restent sous `/administratio/transactions/:id/…`.
      class ReconciliationController < BaseController
        PER_PAGE = 50
        VIEWS = %w[to_process ignored reconciled].freeze
        GESTES = { expense: "reconcile", revenue: "reconcile", vat_declaration: "reconcile",
                   km: "reconcile_km", payment: "reconcile_inscription",
                   inscription: "reconcile_inscription" }.freeze

        # GET /administratio/reconciliation
        def show
          view = params[:view].presence_in(VIEWS) || "to_process"
          mouvements = current_hub.transactions
          mouvements = mouvements.where(date: Date.new(annee).all_year) if annee
          base = mouvements.to_reconcile
          months = base.distinct.pluck(Arel.sql("date_trunc('month', date)::date")).compact.sort.reverse
          @clotures = exercices_clotures

          corps = {
            view: view, year: annee,
            counts: { to_process: base.count, ignored: mouvements.ignored_manual.count,
                      reconciled: mouvements.where.not(reconciled_document_id: nil).count },
            total_open_cents: base.sum("ABS(amount_cents)").to_i,
            months: months.map { _1.strftime("%Y-%m") },
            # Les comptes du hub, comme #76 : le filtre de compte de l'écran.
            accounts: current_hub.cash_accounts.ordered.map { |a| { id: a.id, name: a.name, kind: a.kind } },
            filtered: filtre_actif?(months)
          }
          corps.merge!(
            case view
            when "to_process" then file(filtrer(base, months))
            when "ignored"
              page_de(filtrer(mouvements.ignored_manual, months).recent.includes(:cash_account)) { ligne(_1) }
            when "reconciled"
              page_de(filtrer(mouvements.where.not(reconciled_document_id: nil), months).recent
                        .includes(:cash_account, :reconciled_document)) { ligne(_1).merge(reconciled_document: piece(_1)) }
            end
          )
          render json: corps
        end

        # GET /administratio/reconciliation/search?transaction_id=&q= : « Chercher
        # une autre pièce » : dépenses et recettes ouvertes, tous montants, par
        # nom, tiers ou référence (`Transaction::RecherchePieces`).
        def search
          tx = current_hub.transactions.find(params.require(:transaction_id))
          q = params[:q].to_s.strip
          resultats = q.present? ? ::Transaction::RecherchePieces.new(current_hub, tx, q).resultats : []
          # Une pièce négative (note de crédit) attend le sens contraire : son
          # bouton répondrait 422 direction_mismatch, on ne la propose pas.
          resultats = resultats.reject { _1.record.total_incl_vat_cents.to_i.negative? }
          render json: {
            transaction_id: tx.id, q: q,
            results: resultats.map do |r|
              {
                kind: r.kind, id: r.record.id, title: r.titre, date: r.date&.iso8601, days_apart: r.ecart_jours,
                counterparty: r.tiers, status: r.statut, amount_cents: r.montant_cents, amount_gap_cents: r.ecart_cents,
                settled: r.solde?, url: lien_piece(r.record),
                action: { method: "POST", path: "/administratio/transactions/#{tx.id}/reconcile",
                          params: { document_type: r.document_type, document_id: r.record.id } }
              }
            end
          }
        end

        # GET /administratio/reconciliation/registrations?transaction_id= : the
        # Academy activities with something left to collect and who owes what, to
        # share ONE incoming transfer among several registrations
        # (`Transaction::OpenRegistrations`). Nothing for an outgoing movement.
        def registrations
          tx = current_hub.transactions.find(params.require(:transaction_id))
          render json: {
            transaction_id: tx.id, amount_cents: tx.amount_cents,
            sessions: tx.credit? ? ::Transaction::OpenRegistrations.new(current_hub, tx).sessions : [],
            action: { method: "POST", path: "/administratio/transactions/#{tx.id}/reconcile_registrations" }
          }
        end

        private

        def annee
          a = params[:year].to_i
          a if a.between?(2000, 2100)
        end

        def compte = (@compte ||= params[:account_id].presence && current_hub.cash_accounts.find_by(id: params[:account_id]))
        def sens = params[:direction].presence_in(%w[in out])
        def recherche = params[:q].to_s.strip.presence
        def mois(months) = months.detect { _1.strftime("%Y-%m") == params[:month] }
        def filtre_actif?(months) = [ recherche, compte, sens, mois(months) ].any?

        # Les filtres de l'écran : compte, sens, mois, recherche (contrepartie, communication).
        def filtrer(scope, months)
          scope = scope.where(cash_account_id: compte.id) if compte
          scope = (sens == "in" ? scope.credits : scope.debits) if sens
          if (m = mois(months))
            scope = scope.where(date: m..m.end_of_month)
          end
          if recherche
            scope = scope.where("counterpart ILIKE :q OR memo ILIKE :q", q: "%#{ActiveRecord::Base.sanitize_sql_like(recherche)}%")
          end
          scope
        end

        # La file : tous les mouvements filtrés, notés en une passe, les
        # évidents d'abord puis par date, paginée en mémoire comme l'écran.
        def file(scope)
          tous = scope.recent.includes(:cash_account).to_a
          moteur = ::Transaction::Propositions.new(current_hub, tous)
          prets, reste = tous.partition { moteur.evidente(_1) }
          file = prets + reste
          pages = [ (file.size.to_f / PER_PAGE).ceil, 1 ].max
          page = params[:page].to_i.clamp(1, pages)
          {
            ready_count: prets.size, total_count: file.size, page: page, pages: pages, per_page: PER_PAGE,
            movements: (file.slice((page - 1) * PER_PAGE, PER_PAGE) || []).map { |tx| ligne_a_traiter(tx, moteur) }
          }
        end

        def page_de(scope, &)
          total = scope.count
          pages = [ (total.to_f / PER_PAGE).ceil, 1 ].max
          page = params[:page].to_i.clamp(1, pages)
          { total_count: total, page: page, pages: pages, per_page: PER_PAGE,
            movements: scope.limit(PER_PAGE).offset((page - 1) * PER_PAGE).map(&) }
        end

        def ligne(tx)
          TransactionResource.new(tx).to_h.merge(
            direction: tx.direction,
            cash_account: tx.cash_account && { id: tx.cash_account.id, name: tx.cash_account.name, kind: tx.cash_account.kind },
            fiscal_locked: @clotures.fetch(tx.cash_account&.structure_id, []).any? { |r| r.cover?(tx.date) }
          )
        end

        # L'indice de la file v1 (`rapprochement_indice`) : sûr, N pistes,
        # seulement des faibles, aucune.
        def ligne_a_traiter(tx, moteur)
          propositions = moteur.pour(tx)
          evidente = moteur.evidente(tx)
          pistes = propositions.reject(&:faible?).size
          niveau = if evidente&.sur? then "sur"
          elsif pistes.positive? then "piste"
          elsif propositions.any? then "faible"
          else "aucune"
          end
          ligne(tx).merge(
            ready: evidente.present?, hint: { level: niveau, leads: pistes },
            create_document: tx.debit? ? "expense" : "revenue",
            propositions: propositions.map { |p| proposition_json(tx, p, evidente) }
          )
        end

        def proposition_json(tx, p, evidente)
          parametres = case p.kind
          when :km then { claim_id: p.record.id }
          when :payment then { payment_id: p.record.id }
          when :inscription then { participant_id: p.record.id }
          else { document_type: p.document_type, document_id: p.record.id }
          end
          {
            kind: p.kind, id: p.record.id, title: p.titre, date: p.date&.iso8601, days_apart: p.ecart_jours,
            counterparty: p.tiers, reference: p.reference, status: p.statut,
            amount_cents: p.montant_cents, amount_gap_cents: p.ecart_cents,
            level: p.niveau, score: p.score, reasons: p.raisons, warnings: p.alertes,
            obvious: evidente&.cle == p.cle, url: (p.kind == :inscription ? ::Administratio::LiensReact.inscription(p.record) : (lien_piece(p.record) if p.document?)),
            action: { method: "POST", path: "/administratio/transactions/#{tx.id}/#{GESTES.fetch(p.kind)}", params: parametres }
          }
        end

        def piece(tx)
          doc = tx.reconciled_document
          doc && { type: tx.reconciled_document_type, id: doc.id, name: doc.try(:name), url: lien_piece(doc) }
        end

        # La cible des liens de l'écran Rapprochement (`rapprochement_lien_piece`).
        def lien_piece(record)
          ::Administratio::LiensReact.piece_rapprochee(record)
        end

        # Les exercices clôturés du hub, par structure, lus une fois par requête.
        def exercices_clotures
          current_hub.fiscal_years.closed.pluck(:structure_id, :starts_on, :ends_on)
                     .group_by(&:first).transform_values { |l| l.map { |_, du, au| du..au } }
        end
      end
    end
  end
end
