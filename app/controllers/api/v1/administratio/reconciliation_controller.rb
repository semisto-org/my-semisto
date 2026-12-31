module Api
  module V1
    module Administratio
      # A6 : Administratif › Rapprochement en API, jumeau de l'écran v1
      # (`Administratio::ReconciliationController`, #1580) : les trois vues (à
      # traiter, écartés, rapprochés) et leurs compteurs, les filtres (recherche,
      # compte, sens, mois), et pour la file À TRAITER chaque mouvement avec ses
      # propositions notées par le MÊME moteur (`Transaction::ProposalsList`),
      # calculées en une passe pour toute la file : aucun appel par ligne. La
      # recherche d'une autre pièce (tous montants) est `search`. Les gestes
      # (rapprocher, défaire, écarter, remettre, payer une note km, encaisser
      # un paiement) restent sous `/administratio/transactions/:id/…`.
      class ReconciliationController < BaseController
        PER_PAGE = 50
        VIEWS = %w[to_process ignored reconciled].freeze
        ACTIONS = { expense: "reconcile", revenue: "reconcile", vat_declaration: "reconcile",
                   km: "reconcile_km", payment: "reconcile_inscription",
                   inscription: "reconcile_inscription" }.freeze

        # GET /administratio/reconciliation
        def show
          view = params[:view].presence_in(VIEWS) || "to_process"
          transactions = current_hub.transactions
          transactions = transactions.where(date: Date.new(annee).all_year) if annee
          base = transactions.to_reconcile
          months = base.distinct.pluck(Arel.sql("date_trunc('month', date)::date")).compact.sort.reverse
          @closings = closed_fiscal_years

          body = {
            view: view, year: annee,
            counts: { to_process: base.count, ignored: transactions.ignored_manual.count,
                      reconciled: transactions.where.not(reconciled_document_id: nil).count },
            total_open_cents: base.sum("ABS(amount_cents)").to_i,
            months: months.map { _1.strftime("%Y-%m") },
            # Les comptes du hub, comme #76 : le filtre de compte de l'écran.
            accounts: current_hub.cash_accounts.ordered.map { |a| { id: a.id, name: a.name, kind: a.kind } },
            filtered: active_filter?(months)
          }
          body.merge!(
            case view
            when "to_process" then file(filter(base, months))
            when "ignored"
              page_of(filter(transactions.ignored_manual, months).recent.includes(:cash_account)) { ligne(_1) }
            when "reconciled"
              page_of(filter(transactions.where.not(reconciled_document_id: nil), months).recent
                        .includes(:cash_account, :reconciled_document)) { ligne(_1).merge(reconciled_document: piece(_1)) }
            end
          )
          render json: body
        end

        # GET /administratio/reconciliation/search?transaction_id=&q= : « Chercher
        # une autre pièce » : dépenses et recettes ouvertes, tous montants, par
        # nom, tiers ou référence (`Transaction::RecordSearch`).
        def search
          tx = current_hub.transactions.find(params.require(:transaction_id))
          q = params[:q].to_s.strip
          results = q.present? ? ::Transaction::RecordSearch.new(current_hub, tx, q).resultats : []
          # Une pièce négative (note de crédit) attend le sens contraire : son
          # bouton répondrait 422 direction_mismatch, on ne la propose pas.
          results = results.reject { _1.record.total_incl_vat_cents.to_i.negative? }
          render json: {
            transaction_id: tx.id, q: q,
            results: results.map do |r|
              {
                kind: r.kind, id: r.record.id, title: r.titre, date: r.date&.iso8601, days_apart: r.gap_days,
                counterparty: r.tiers, status: r.statut, amount_cents: r.amount_cents, amount_gap_cents: r.gap_cents,
                settled: r.solde?, url: record_link(r.record),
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

        def compte = (@account ||= params[:account_id].presence && current_hub.cash_accounts.find_by(id: params[:account_id]))
        def direction = params[:direction].presence_in(%w[in out])
        def recherche = params[:q].to_s.strip.presence
        def mois(months) = months.detect { _1.strftime("%Y-%m") == params[:month] }
        def active_filter?(months) = [ recherche, compte, direction, mois(months) ].any?

        # Les filtres de l'écran : compte, sens, mois, recherche (contrepartie, communication).
        def filter(scope, months)
          scope = scope.where(cash_account_id: compte.id) if compte
          scope = (direction == "in" ? scope.credits : scope.debits) if direction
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
          all = scope.recent.includes(:cash_account).to_a
          engine = ::Transaction::ProposalsList.new(current_hub, all)
          ready, remainder = all.partition { engine.evidente(_1) }
          file = ready + remainder
          pages = [ (file.size.to_f / PER_PAGE).ceil, 1 ].max
          page = params[:page].to_i.clamp(1, pages)
          {
            ready_count: ready.size, total_count: file.size, page: page, pages: pages, per_page: PER_PAGE,
            movements: (file.slice((page - 1) * PER_PAGE, PER_PAGE) || []).map { |tx| to_process_row(tx, engine) }
          }
        end

        def page_of(scope, &)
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
            fiscal_locked: @closings.fetch(tx.cash_account&.structure_id, []).any? { |r| r.cover?(tx.date) }
          )
        end

        # L'indice de la file v1 (`reconciliation_index`) : sûr, N pistes,
        # seulement des faibles, aucune.
        def to_process_row(tx, engine)
          proposals = engine.pour(tx)
          obvious = engine.evidente(tx)
          tracks = proposals.reject(&:faible?).size
          level = if obvious&.sur? then "sur"
          elsif tracks.positive? then "piste"
          elsif proposals.any? then "faible"
          else "aucune"
          end
          ligne(tx).merge(
            ready: obvious.present?, hint: { level: level, leads: tracks },
            create_document: tx.debit? ? "expense" : "revenue",
            propositions: proposals.map { |p| proposal_json(tx, p, obvious) }
          )
        end

        def proposal_json(tx, p, obvious)
          parameters = case p.kind
          when :km then { claim_id: p.record.id }
          when :payment then { payment_id: p.record.id }
          when :inscription then { participant_id: p.record.id }
          else { document_type: p.document_type, document_id: p.record.id }
          end
          {
            kind: p.kind, id: p.record.id, title: p.titre, date: p.date&.iso8601, days_apart: p.gap_days,
            counterparty: p.tiers, reference: p.reference, status: p.statut,
            amount_cents: p.amount_cents, amount_gap_cents: p.gap_cents,
            level: p.niveau, score: p.score, reasons: p.reasons, warnings: p.alerts,
            obvious: obvious&.cle == p.cle, url: (p.kind == :inscription ? ::Administratio::ReactLinks.inscription(p.record) : (record_link(p.record) if p.document?)),
            action: { method: "POST", path: "/administratio/transactions/#{tx.id}/#{ACTIONS.fetch(p.kind)}", params: parameters }
          }
        end

        def piece(tx)
          doc = tx.reconciled_document
          doc && { type: tx.reconciled_document_type, id: doc.id, name: doc.try(:name), url: record_link(doc) }
        end

        # La cible des liens de l'écran Rapprochement (`reconciliation_record_link`).
        def record_link(record)
          ::Administratio::ReactLinks.reconciled_record(record)
        end

        # Les exercices clôturés du hub, par structure, lus une fois par requête.
        def closed_fiscal_years
          current_hub.fiscal_years.closed.pluck(:structure_id, :starts_on, :ends_on)
                     .group_by(&:first).transform_values { |l| l.map { |_, du, to| du..to } }
        end
      end
    end
  end
end
