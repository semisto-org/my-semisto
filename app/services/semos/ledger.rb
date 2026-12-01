module Semos
  # LE SEUL CHEMIN D'ÉCRITURE DU GRAND LIVRE SEMOS (epic #826, ISC-216→219).
  #
  #   Semos::Ledger.post!(debit:, credit:, amount_cents:, kind:, memo:, source:, actor:)
  #   Semos::Ledger.reverse!(entry, actor:, memo:)
  #   Semos::Ledger.verify_chain
  #
  # Une écriture se pose en une transaction, dans cet ordre fixe (le même pour
  # tous les écrivains, donc pas d'interblocage) :
  #   1. verrouiller les deux comptes (`FOR UPDATE`, par id croissant) ;
  #   2. vérifier les règles — sortes de comptes, gel, plancher calculé SOUS
  #      verrou (ISC-218 : deux dépenses simultanées ne peuvent pas passer
  #      ensemble sous le plancher) ;
  #   3. prendre le verrou du registre (verrou consultatif de transaction) et
  #      chaîner l'écriture à la dernière (D5).
  class Ledger
    class Error < StandardError; end
    class FloorReached < Error; end
    class Refused < Error; end

    # Verrou consultatif du registre : une seule chaîne, un seul écrivain à la fois.
    CHAIN_LOCK_KEY = 0x5E305 # « SEMOS »

    VerifyResult = Struct.new(:ok, :checked, :broken_at, :reason, keyword_init: true) do
      def ok? = ok
    end

    class << self
      def post!(debit:, credit:, amount_cents:, kind:, memo: nil, source: nil, source_label: nil,
                occurred_on: Date.current, actor: nil, reversed_entry: nil)
        kind = kind.to_s
        amount_cents = Integer(amount_cents)
        raise Refused, I18n.t("semos.errors.amount_positive") unless amount_cents.positive?
        raise Refused, I18n.t("semos.errors.future_date") if occurred_on > Date.current

        SemosEntry.transaction do
          debit, credit = lock_accounts!(debit, credit)
          check_kind!(kind, debit, credit, reversed_entry, amount_cents)
          check_status!(kind, debit, credit)
          policy = policy_for!(debit, credit, occurred_on)
          check_floor!(kind, debit, amount_cents, occurred_on)

          append!(
            debit_account: debit, credit_account: credit, amount_cents: amount_cents, kind: kind,
            occurred_on: occurred_on, memo: memo.presence, source: source,
            source_label: source_label.presence || default_source_label(source),
            policy: policy, policy_snapshot: policy.snapshot,
            reversed_entry: reversed_entry, created_by: actor
          )
        end
      end

      # Contre-passation (ISC-217) : l'écriture miroir, qui nomme celle qu'elle
      # annule. Elle passe outre le plancher et le gel — sans quoi une erreur sur
      # un compte déjà dépensé ne serait jamais corrigeable. Une écriture ne se
      # contre-passe qu'une fois, et une contre-passation ne se contre-passe pas :
      # on pose une nouvelle écriture.
      def reverse!(entry, actor: nil, memo: nil, occurred_on: Date.current)
        raise Refused, I18n.t("semos.errors.reversal_of_reversal") if entry.kind == "reversal"
        raise Refused, I18n.t("semos.errors.already_reversed") if entry.reversed?

        post!(
          debit: entry.credit_account, credit: entry.debit_account, amount_cents: entry.amount_cents,
          kind: "reversal", memo: memo, source: entry.source, source_label: entry.source_label,
          occurred_on: occurred_on, actor: actor, reversed_entry: entry
        )
      rescue ActiveRecord::RecordNotUnique
        raise Refused, I18n.t("semos.errors.already_reversed")
      end

      # Relit toute la chaîne et recalcule chaque empreinte. Renvoie où elle casse,
      # et pourquoi — une ligne réécrite, supprimée ou insérée hors du registre.
      def verify_chain(batch_size: 1_000)
        expected_prev = SemosEntry::GENESIS_HASH
        expected_sequence = 1
        checked = 0
        last_sequence = 0

        loop do
          batch = SemosEntry.where("sequence > ?", last_sequence).order(:sequence).limit(batch_size).to_a
          break if batch.empty?

          batch.each do |entry|
            reason =
              if entry.sequence != expected_sequence then :missing_entry
              elsif entry.prev_hash != expected_prev then :broken_link
              elsif entry.compute_hash != entry.entry_hash then :altered_entry
              end
            return VerifyResult.new(ok: false, checked: checked, broken_at: entry.sequence, reason: reason) if reason

            expected_prev = entry.entry_hash
            expected_sequence += 1
            checked += 1
          end
          last_sequence = batch.last.sequence
        end

        VerifyResult.new(ok: true, checked: checked, broken_at: nil, reason: nil)
      end

      private

      def lock_accounts!(debit, credit)
        ids = [ debit, credit ].map { |a| a.is_a?(SemosAccount) ? a.id : a }
        raise Refused, I18n.t("semos.errors.same_account") if ids.uniq.size < 2
        locked = SemosAccount.where(id: ids).order(:id).lock.index_by(&:id)
        raise ActiveRecord::RecordNotFound, "compte Semos introuvable" unless locked.size == 2
        [ locked.fetch(ids[0]), locked.fetch(ids[1]) ]
      end

      def check_kind!(kind, debit, credit, reversed_entry, amount_cents)
        debitable, creditable = SemosEntry::KINDS.fetch(kind) { raise Refused, I18n.t("semos.errors.unknown_kind", kind: kind) }
        unless debitable.include?(debit.kind) && creditable.include?(credit.kind)
          raise Refused, I18n.t("semos.errors.kind_mismatch", kind: kind, debit: debit.kind, credit: credit.kind)
        end
        raise Refused, I18n.t("semos.errors.cross_hub") if debit.hub_id != credit.hub_id

        if kind == "reversal"
          mirror = reversed_entry &&
            reversed_entry.debit_account_id == credit.id && reversed_entry.credit_account_id == debit.id &&
            reversed_entry.amount_cents == amount_cents
          raise Refused, I18n.t("semos.errors.reversal_mismatch") unless mirror
        elsif reversed_entry
          raise Refused, I18n.t("semos.errors.reversal_mismatch")
        end
      end

      def check_status!(kind, debit, credit)
        return if kind == "reversal"
        [ debit, credit ].each do |account|
          raise Refused, I18n.t("semos.errors.closed_account", account: account.label) if account.closed?
        end
        if SemosEntry::SPENDING_KINDS.include?(kind) && !debit.active?
          raise Refused, I18n.t("semos.errors.frozen_account", account: debit.label)
        end
      end

      # Un hub sans règle en vigueur n'a pas de Semos (D9).
      def policy_for!(debit, _credit, occurred_on)
        SemosPolicy.in_force_on(debit.hub, occurred_on) ||
          raise(Refused, I18n.t("semos.errors.no_policy", hub: debit.hub.name))
      end

      def check_floor!(kind, debit, amount_cents, occurred_on)
        return unless SemosEntry::SPENDING_KINDS.include?(kind)
        floor = debit.floor_cents(on: occurred_on)
        return if floor.nil?
        after = debit.balance_cents - amount_cents
        return if after >= floor
        raise FloorReached, I18n.t("semos.errors.floor_reached",
          account: debit.label, balance: format_semos(debit.balance_cents), floor: format_semos(floor))
      end

      def append!(attributes)
        SemosEntry.connection.execute("SELECT pg_advisory_xact_lock(#{CHAIN_LOCK_KEY})")
        last = SemosEntry.order(sequence: :desc).select(:sequence, :entry_hash).first
        entry = SemosEntry.new(attributes)
        entry.sequence = (last&.sequence || 0) + 1
        entry.prev_hash = last&.entry_hash || SemosEntry::GENESIS_HASH
        entry.created_at = Time.current.floor(6) # précision de PostgreSQL : l'empreinte doit se recalculer à l'identique
        entry.entry_hash = entry.compute_hash
        entry.save!
        entry
      end

      def default_source_label(source)
        return nil if source.nil?
        "#{source.class.model_name.human} ##{source.id}"
      end

      def format_semos(cents)
        ActiveSupport::NumberHelper.number_to_rounded(cents / 100.0, precision: 2, strip_insignificant_zeros: true, separator: ",")
      end
    end
  end
end
