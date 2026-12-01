module Semos
  # LE PORTEFEUILLE D'UN MEMBRE (epic #826 phase 3, ISC-212, ISC-1601).
  #
  #   Semos::Wallet.hub_for(member)       # où ses Semos sont domiciliés, s'ils sont ouverts
  #   Semos::Wallet.activate!(member, accepted_version:)
  #   Semos::Wallet.accept_charter!(member, accepted_version:)
  #   Semos::Wallet.statement(wallet)     # l'historique, solde courant compris
  #
  # Activer son portefeuille, c'est accepter la charte (article 12) : les deux
  # se font ensemble, en une transaction, avec le crédit d'activation. Seul le
  # membre lui-même peut le faire — pas un admin qui ouvre son portail.
  class Wallet
    class NotOpen < Ledger::Refused; end
    class AlreadyActive < Ledger::Refused; end
    class CharterNotAccepted < Ledger::Refused; end

    Line = Data.define(:entry, :amount_cents, :balance_cents, :label, :detail)

    class << self
      # Le hub dont la règle s'applique au membre : celui de son portefeuille
      # s'il en a un ; sinon le plus ancien hub où il adhère et où les Semos
      # sont ouverts (une règle en vigueur). `nil` : pas (encore) de Semos pour lui.
      def hub_for(member, on: Date.current)
        return nil if member.nil?
        wallet = SemosAccount.wallet_of(member)
        return wallet.hub if wallet
        member.member_enrollments.includes(:hub).order(:created_at, :id).map(&:hub)
              .find { |hub| SemosPolicy.in_force_on(hub, on) }
      end

      def activate!(member, accepted_version:)
        check_version!(accepted_version)
        SemosAccount.transaction do
          member.lock! # deux clics simultanés : un seul portefeuille, un seul crédit
          raise AlreadyActive, I18n.t("semos.wallet.errors.already_active") if SemosAccount.wallet_of(member)
          hub = hub_for(member) || raise(NotOpen, I18n.t("semos.wallet.errors.not_open"))
          policy = SemosPolicy.current_for(hub)
          # Le crédit d'activation ne se donne qu'une fois dans une vie : un
          # membre qui revient après une clôture ne le reçoit pas une seconde fois.
          first_wallet = !SemosAccount.wallets.exists?(member_id: member.id)

          wallet = SemosAccount.create!(hub: hub, kind: "member", member: member, activated_at: Time.current)
          acceptance = record_acceptance!(member, hub, policy)
          if first_wallet && policy.initial_credit_cents.positive?
            Ledger.post!(
              debit: SemosAccount.system!(hub, :emission), credit: wallet,
              amount_cents: policy.initial_credit_cents, kind: "initial_grant",
              source: acceptance, source_label: I18n.t("semos.wallet.charter_label", version: acceptance.version)
            )
          end
          wallet
        end
      end

      # Nouvel accord à une nouvelle version de la charte, pour un portefeuille
      # déjà ouvert. Idempotent.
      def accept_charter!(member, accepted_version:)
        check_version!(accepted_version)
        SemosCharterAcceptance.transaction do
          member.lock!
          wallet = SemosAccount.wallet_of(member) || raise(NotOpen, I18n.t("semos.wallet.errors.no_wallet"))
          SemosCharterAcceptance.find_by(member_id: member.id, version: SemosCharter::VERSION) ||
            record_acceptance!(member, wallet.hub, SemosPolicy.current_for(wallet.hub) || raise(NotOpen, I18n.t("semos.wallet.errors.not_open")))
        end
      end

      def needs_acceptance?(member)
        SemosAccount.wallet_of(member).present? && !SemosCharterAcceptance.current_for?(member)
      end

      # L'historique vu du portefeuille, le plus récent d'abord, avec le solde
      # après chaque mouvement.
      def statement(wallet)
        running = 0
        lines = wallet.entries.includes(debit_account: %i[member pole], credit_account: %i[member pole]).map do |entry|
          incoming = entry.credit_account_id == wallet.id
          amount = incoming ? entry.amount_cents : -entry.amount_cents
          running += amount
          other = incoming ? entry.debit_account : entry.credit_account
          Line.new(entry: entry, amount_cents: amount, balance_cents: running,
                   label: I18n.t("semos.entries.kinds.#{entry.kind}"), detail: detail_for(entry, other, incoming))
        end
        lines.reverse
      end

      private

      def check_version!(accepted_version)
        return if accepted_version.to_s == SemosCharter::VERSION.to_s
        raise CharterNotAccepted, I18n.t("semos.wallet.errors.charter_not_accepted")
      end

      def record_acceptance!(member, hub, policy)
        charter = SemosCharter.new(policy)
        SemosCharterAcceptance.create!(
          member: member, hub: hub, version: charter.version,
          body: charter.to_text, body_digest: charter.digest, accepted_at: Time.current
        )
      end

      # Ce qu'on dit d'un mouvement, en plus de sa sorte : le texte saisi s'il y
      # en a un, sinon l'autre partie quand c'est une personne ou un pôle. Un
      # transfert entre membres dit les deux : « de Léa · Greffe de pommiers ».
      def detail_for(entry, other, incoming)
        party = I18n.t(incoming ? "semos.wallet.from" : "semos.wallet.to", name: other.label) if other.member_wallet? || other.pole_wallet?
        return [ party, entry.memo ].compact.join(" · ") if entry.kind == "transfer"
        entry.memo.presence || party
      end
    end
  end
end
