module Semos
  # LES TRANSFERTS ENTRE MEMBRES (epic #826, D17 b, D18, P33, P34, P37, P50, ISC-1609).
  #
  #   Semos::Transfer.transfer!(from: member, to: member, amount: "2,5", memo: "Greffe de pommiers")
  #   Semos::Transfer.recipients_for(member)   # à qui ce membre peut envoyer
  #
  # Le débouché structurel des Semos (D17 b) : un membre rend un service lié aux
  # plantes à un autre (un coup de main au jardin, une greffe, des boutures),
  # l'autre le paie en Semos — 1 heure de service = 1 Semos. Les Semos
  # circulent entre membres au lieu de remonter vers l'ASBL.
  #
  # IMMÉDIAT ET DÉFINITIF (P33) : l'écriture part tout de suite, sans
  # annulation unilatérale. Se tromper se répare par un transfert en retour,
  # que seul le destinataire peut décider. D'où la confirmation explicite à
  # l'écran, et l'objet obligatoire : on dit toujours pour quoi on paie (c'est
  # aussi ce qui garde la frontière de D18 — des activités, pas l'entraide du
  # quotidien).
  #
  # Ce que le registre vérifie déjà (`Semos::Ledger`) : le plancher de celui qui
  # envoie, un portefeuille gelé ne dépense pas. Ce qu'on vérifie ici : un
  # destinataire au portefeuille actif dans le MÊME hub (une règle par hub, D9),
  # jamais soi-même, un montant au centième.
  #
  # Le destinataire est prévenu par email (P37) — un crédit silencieux n'est pas
  # un paiement reçu.
  class Transfer
    class Refused < Ledger::Refused; end

    MEMO_MAX = 140

    class << self
      def transfer!(from:, to:, amount:, memo:)
        sender = SemosAccount.wallet_of(from) or raise Refused, I18n.t("semos.transfer.errors.no_wallet")
        recipient = to && SemosAccount.wallet_of(to)
        raise Refused, I18n.t("semos.transfer.errors.no_recipient") unless recipient&.active?
        raise Refused, I18n.t("semos.transfer.errors.self") if recipient.id == sender.id
        raise Refused, I18n.t("semos.transfer.errors.other_hub") unless recipient.hub_id == sender.hub_id
        cents = parse_amount(amount) or raise Refused, I18n.t("semos.transfer.errors.amount")
        text = memo.to_s.squish
        raise Refused, I18n.t("semos.transfer.errors.memo") if text.blank?
        raise Refused, I18n.t("semos.transfer.errors.memo_too_long", max: MEMO_MAX) if text.length > MEMO_MAX

        entry = Ledger.post!(debit: sender, credit: recipient, amount_cents: cents, kind: "transfer",
                             memo: text, source_label: text)
        notify(entry, from, to)
        entry
      end

      # Les membres à qui on peut envoyer : un portefeuille actif dans le même
      # hub, et une présence dans l'annuaire (P34 : on choisit une personne
      # qu'on reconnaît, photo à l'appui). Soi-même exclu.
      def recipients_for(member)
        sender = SemosAccount.wallet_of(member)
        return Member.none unless sender
        Member.joins(:semos_accounts)
              .merge(SemosAccount.wallets.where(hub_id: sender.hub_id, status: "active"))
              .where(visible_in_directory: true)
              .where.not(id: member.id)
              .order(:name)
      end

      def recipient?(member, other) = other.present? && recipients_for(member).exists?(id: other.id)

      # « 2 », « 2,5 », « 0.25 » → centi-Semos ; nil si ce n'est pas un montant
      # positif au centième.
      def parse_amount(value)
        text = value.to_s.strip.tr(",", ".")
        return nil unless text.match?(/\A\d+(\.\d{1,2})?\z/)
        cents = (BigDecimal(text) * 100).to_i
        cents.positive? ? cents : nil
      end

      private

      # The email leaves once the entry is committed, never before: inside an
      # outer transaction (the API's idempotent send) a rollback must not tell
      # the recipient about Semos that never left, and the queue, which lives in
      # its own database, must not run the job before the entry is visible.
      def notify(entry, from, to)
        return if to.email.blank?
        ActiveRecord.after_all_transactions_commit do
          MySemistoMailer.semos_received(entry_id: entry.id, from_name: from.name.to_s, member: to).deliver_later
        end
      end
    end
  end
end
