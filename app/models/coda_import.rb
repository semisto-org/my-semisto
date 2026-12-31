# Administratio — un IMPORT CODA (audit comptable 2026-10-20, priorité 7) : un
# extrait bancaire belge (`CodaStatement`) versé dans le grand livre d'un compte.
#
# Chaque mouvement de l'extrait a une EMPREINTE (`Movement#fingerprint`, plus un
# rang quand deux mouvements identiques tombent le même jour), posée dans
# `transactions.bank_ref` et unique par compte. Trois cas, dans cet ordre :
#
#   • déjà là     — l'empreinte existe sur le compte (exports qui se chevauchent) :
#                   on ne touche à rien ;
#   • reconnu     — un mouvement saisi À LA MAIN, sans empreinte, même montant, à
#                   trois jours près : c'est lui (les relevés encodés un à un
#                   avant l'import). Il reçoit l'empreinte, rien d'autre ne change ;
#   • créé        — un nouveau mouvement, à la date de comptabilisation, avec la
#                   contrepartie et la communication. Un versement Stripe est
#                   écarté d'office quand le hub tient un compte Stripe : ses
#                   recettes y sont déjà, le rapprocher les compterait deux fois.
#
# L'import garde la trace de tout (fichier, soldes, compteurs) et se défait tant
# qu'aucun mouvement créé n'a été rapproché. Le contrôle de l'extrait compare le
# nouveau solde de la banque au solde du grand livre à la même date.
class CodaImport < ApplicationRecord
  ADOPTION_DAYS = 3

  class Refused < StandardError; end

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :cash_account
  belongs_to :imported_by, class_name: "User", optional: true
  has_many :transactions, dependent: :nullify
  has_one_attached :file

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  # Ce qu'un import ferait, mouvement par mouvement — l'aperçu et l'import
  # partagent ce plan, si bien que l'aperçu ne ment jamais.
  Step = Struct.new(:movement, :bank_ref, :action, :transaction, :ignored, keyword_init: true)
  Plan = Struct.new(:statement, :cash_account, :steps, keyword_init: true) do
    def count(action) = steps.count { |s| s.action == action }
    def ignored_count = steps.count { |s| s.action == :create && s.ignored }
  end

  # Le texte d'un fichier déposé : UTF-8 s'il l'est, sinon Latin-1 (les banques
  # belges exportent encore les accents en ISO-8859-1).
  def self.text_from(raw)
    text = raw.to_s.dup.force_encoding("UTF-8")
    text.valid_encoding? ? text : text.force_encoding("ISO-8859-1").encode("UTF-8")
  end

  # Lit le fichier, vérifie qu'il est bien celui du compte et prépare le plan.
  # Lève `Refused` (message lisible) si le fichier est illisible ou d'un autre compte.
  def self.plan(cash_account, text)
    statement = CodaStatement.parse(text_from(text))
    raise Refused, I18n.t("administratio.coda_imports.err.cash_account") if cash_account.cash_register?
    known = cash_account.iban.to_s.gsub(/\s/, "").upcase
    if known.present? && statement.iban.present? && known != statement.iban
      raise Refused, I18n.t("administratio.coda_imports.err.other_account", file: statement.iban, account: known)
    end
    raise Refused, I18n.t("administratio.coda_imports.err.unbalanced") unless statement.balanced?

    Plan.new(statement: statement, cash_account: cash_account, steps: steps_for(cash_account, statement))
  rescue CodaStatement::Invalid => e
    raise Refused, I18n.t("administratio.coda_imports.err.invalid", detail: e.message)
  end

  # Importe pour de bon. Tout ou rien : un mouvement refusé (exercice clôturé…)
  # annule l'import entier, avec son motif.
  def self.import!(cash_account:, text:, filename:, user: nil)
    plan = plan(cash_account, text)
    statement = plan.statement
    transaction do
      if cash_account.iban.blank? && statement.iban.present?
        cash_account.update!(iban: statement.iban)
      end
      import = create!(hub: cash_account.hub, cash_account: cash_account, imported_by: user,
                       filename: filename.to_s.first(255), account_iban: statement.iban.to_s,
                       old_balance_on: statement.old_balance_on, old_balance_cents: statement.old_balance_cents,
                       new_balance_on: statement.new_balance_on, new_balance_cents: statement.new_balance_cents,
                       created_count: plan.count(:create), adopted_count: plan.count(:adopt),
                       skipped_count: plan.count(:skip), ignored_count: plan.ignored_count)
      import.file.attach(io: StringIO.new(text_from(text)), filename: filename.presence || "extrait.cod", content_type: "text/plain")
      import.apply!(plan)
      import
    end
  rescue ActiveRecord::RecordInvalid => e
    raise Refused, e.record.errors.full_messages.to_sentence
  end

  def apply!(plan)
    adopted = []
    plan.steps.each do |step|
      m = step.movement
      case step.action
      when :adopt
        step.transaction.update_columns(bank_ref: step.bank_ref)
        adopted << step.transaction.id
      when :create
        cash_account.transactions.create!(
          coda_import: self, bank_ref: step.bank_ref, source: "manual",
          date: m.entry_date, amount_cents: m.amount_cents,
          counterpart: m.counterparty_name.to_s.squish.first(255), memo: m.memo.presence,
          status: step.ignored ? "ignored" : "unmatched"
        )
      end
    end
    update_columns(adopted_transaction_ids: adopted)
  end

  def undone? = undone_at.present?

  # Les mouvements créés déjà rapprochés empêchent de défaire l'import.
  def blocking_transactions = transactions.where.not(reconciled_document_id: nil)
  def undoable? = !undone? && blocking_transactions.none?

  # Défaire : les mouvements créés partent (au journal, avec ce motif), les
  # mouvements reconnus perdent leur empreinte. La trace de l'import reste.
  def undo!
    raise Refused, I18n.t("administratio.coda_imports.err.undone") if undone?
    blocking = blocking_transactions.count
    raise Refused, I18n.t("administratio.coda_imports.err.reconciled", count: blocking) if blocking.positive?

    self.class.transaction do
      reason = I18n.t("administratio.coda_imports.undo_reason", id: id)
      transactions.find_each do |tx|
        tx.deletion_reason = reason
        tx.destroy!
      end
      cash_account.transactions.where(id: adopted_transaction_ids).update_all(bank_ref: nil)
      update!(undone_at: Time.current)
    end
  rescue ActiveRecord::RecordNotDestroyed => e
    raise Refused, e.record.errors.full_messages.to_sentence
  end

  # Le contrôle de l'extrait : solde du grand livre à la date du nouveau solde,
  # comparé à celui de la banque. nil quand l'extrait ne le dit pas.
  def ledger_balance_cents
    return nil unless new_balance_on
    cash_account.transactions.where(date: ..new_balance_on).sum(:amount_cents)
  end

  def balance_gap_cents
    ledger = ledger_balance_cents
    ledger && new_balance_cents ? ledger - new_balance_cents : nil
  end

  def self.steps_for(cash_account, statement)
    existing = cash_account.transactions.where.not(bank_ref: nil).pluck(:bank_ref).to_set
    stripe = stripe_elsewhere?(cash_account)
    taken = Set.new
    seen = Hash.new(0)
    statement.movements.map do |m|
      fp = m.fingerprint
      seen[fp] += 1
      ref = seen[fp] == 1 ? fp : "#{fp}-#{seen[fp]}"
      if existing.include?(ref)
        Step.new(movement: m, bank_ref: ref, action: :skip)
      elsif (tx = adoptable(cash_account, m, taken))
        taken << tx.id
        Step.new(movement: m, bank_ref: ref, action: :adopt, transaction: tx)
      else
        Step.new(movement: m, bank_ref: ref, action: :create, ignored: stripe && stripe_payout?(m))
      end
    end
  end

  def self.adoptable(cash_account, movement, taken)
    window = (movement.entry_date - ADOPTION_DAYS)..(movement.entry_date + ADOPTION_DAYS)
    cash_account.transactions.where(source: "manual", bank_ref: nil, amount_cents: movement.amount_cents, date: window)
                .where.not(id: taken.to_a)
                .min_by { |tx| [ (tx.date - movement.entry_date).abs, tx.id ] }
  end

  def self.stripe_elsewhere?(cash_account)
    cash_account.hub.cash_accounts.where.not(id: cash_account.id).where("name ILIKE ?", "%stripe%").exists?
  end

  def self.stripe_payout?(movement)
    "#{movement.counterparty_name} #{movement.communication}".match?(/stripe/i)
  end
end
