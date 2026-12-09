# Administratio × Stripe — écriture comptable automatique du flux Stripe LIVE.
#
# Modèle (décision Michael, 2026-07-20) : chaque paiement Stripe est enregistré en
# BRUT sur le compte de trésorerie « Stripe » (recette rapprochée d'office) ; les
# frais sont agrégés en UNE dépense mensuelle (StripeMonthlyFeesJob) ; les payouts
# vers Triodos sont des virements internes (transaction écartée, jamais une pièce).
#
# Idempotence : chaque transaction écrite porte un tag `[stripe-*:id]` dans son memo —
# le même événement (webhook rejoué, backfill re-lancé) ne produit jamais de doublon.
module StripeLedger
  ACCOUNT_NAME = "Stripe"

  module_function

  # Le paiement vient d'être confirmé (Payment#mark_paid!) : transaction brute sur le
  # compte Stripe + recette « encaissée », rapprochées ensemble.
  def record_payment!(payment)
    hub = hub_for(payment)
    return if hub.nil? || payment.amount_cents.to_i <= 0
    return if tagged?(hub, tag = "[stripe-payment:#{payment.id}]")

    date = (payment.paid_at || Time.current).to_date
    tx = account_for(hub).transactions.create!(
      date: date, amount_cents: payment.amount_cents,
      counterpart: payer_name(payment),
      memo: "#{payment.description} #{tag}".strip,
      status: "unmatched", source: "manual"
    )
    fee = payment.payable.is_a?(MembershipFee)
    # 2026-10-29 — un don de la marketplace des membres : un don à Semisto.
    don = payment.payable.is_a?(MarketplaceOrder)
    # 2026-12-09 : la vente d'un bon-cadeau Academy : sa propre recette.
    return record_gift_voucher!(payment, hub, tx, date) if payment.payable.is_a?(GiftVoucher)

    revenue = Revenue.create!(
      hub_id: hub.id, name: payment.description.to_s.presence || "Paiement Stripe",
      category: fee ? "Cotisations" : (don ? MarketplaceOrder::REVENUE_CATEGORY : "Formations"),
      amount_excl_vat_cents: payment.amount_cents, vat_rate: "exempt",
      payment_method: "bank_card", status: "received", date: date, received_at: date,
      contact: payer_contact(payment, hub),
      origine_interne: fee ? "cotisation" : (don ? "don" : "inscription"),
      registration_income: !fee && !don,
      # Une cotisation, comme un don, va tout entière au fonctionnement de l'ASBL
      # (Michael, 2026-10-21).
      contribution_cents: fee || don ? payment.amount_cents : 0
    )
    tx.reconcile_with!(revenue)
    tx
  end

  # 2026-12-09 : LA VENTE D'UN BON-CADEAU. Un bon lié à un type d'activité est
  # un « bon à usage unique » : la TVA est due À LA VENTE, au taux du type de bon
  # (prix TVAC → HT). La recette n'est pas une recette d'inscription : la place
  # réglée plus tard par le bon entre dans le bilan de sa session comme un
  # paiement sans Stripe, et rien ne se compte deux fois.
  def record_gift_voucher!(payment, hub, tx, date)
    voucher = payment.payable
    revenue = Revenue.create!(
      hub_id: hub.id, name: payment.description.to_s, category: GiftVoucher::REVENUE_CATEGORY,
      vat_included: true, amount_euros: payment.amount_cents / 100.0, vat_rate: voucher.revenue_vat_rate,
      payment_method: "bank_card", status: "received",
      date: date, received_at: date, contact: payer_contact(payment, hub),
      origine_interne: "bon_cadeau", registration_income: false, contribution_cents: 0
    )
    tx.reconcile_with!(revenue)
    tx
  end

# Payout Stripe ↔ Triodos : virement interne, transaction écartée. Le crédit
# miroir côté Triodos est écarté lors de la vérification CODA (même montant, ±7 j).
#
# `balance_cents` est l'effet SIGNÉ du payout sur le solde Stripe, tel que sa
# balance transaction le donne : négatif pour un versement vers Triodos,
# POSITIF quand Stripe prélève Triodos pour renflouer un solde passé sous zéro
# (payout « inverse »). Vu le 31/08/2026 : +276 €, écrit −276 € par l'ancien
# `-amount_cents.abs` — 552 € d'écart sur le miroir.
def record_payout!(payout_id:, balance_cents:, date:)
  hub = default_hub
  return if hub.nil? || tagged?(hub, tag = "[stripe-payout:#{payout_id}]")

  libelle = balance_cents.to_i.positive? ? "Prélèvement Triodos pour renflouer le solde Stripe" : "Payout vers Triodos"
  account_for(hub).transactions.create!(
    date: date, amount_cents: balance_cents.to_i, counterpart: "Triodos",
    memo: "#{libelle} #{tag}", status: "ignored", source: "manual"
  )
end

# Recharge du solde Stripe depuis la banque (topup) : virement interne ENTRANT,
# écarté comme un payout. Sans elle, des remboursements financés par une
# recharge creusaient le miroir sans contrepartie (1 680 € en août 2026).
def record_topup!(topup_id:, amount_cents:, date:, description: nil)
  hub = default_hub
  return if hub.nil? || amount_cents.to_i.zero?
  return if tagged?(hub, tag = "[stripe-topup:#{topup_id}]")

  account_for(hub).transactions.create!(
    date: date, amount_cents: amount_cents.to_i.abs, counterpart: "Triodos",
    memo: "Recharge du solde Stripe#{" : #{description}" if description.present?} #{tag}",
    status: "ignored", source: "manual"
  )
end

  # Remboursement d'un paiement : transaction négative laissée « à rapprocher » —
  # l'avoir comptable est une décision humaine (annuler ou créditer la recette).
  def record_refund!(charge_id:, amount_cents:, date:, description: nil)
    hub = default_hub
    return if hub.nil? || tagged?(hub, tag = "[stripe-refund:#{charge_id}]")

    account_for(hub).transactions.create!(
      date: date, amount_cents: -amount_cents.abs, counterpart: "Stripe",
      memo: "Remboursement : #{description.presence || charge_id} #{tag}",
      status: "unmatched", source: "manual"
    )
  end

  # Frais Stripe d'un mois : dépense unique « Stripe processing fees YYYY-MM » +
  # transaction négative rapprochée. Appelé par StripeMonthlyFeesJob et le backfill.
  def record_monthly_fees!(month, total_fee_cents)
    hub = default_hub
    return if hub.nil? || total_fee_cents.to_i <= 0
    return if tagged?(hub, tag = "[stripe-fees:#{month}]")

    date = Date.parse("#{month}-01").end_of_month
    tx = account_for(hub).transactions.create!(
      date: date, amount_cents: -total_fee_cents, counterpart: "Stripe",
      memo: "Frais Stripe #{month} #{tag}", status: "unmatched", source: "manual"
    )
    expense = Expense.create!(
      hub_id: hub.id, supplier: "Stripe", name: "Stripe processing fees #{month}",
      expense_type: "services_and_goods", category: "Frais bancaires",
      amount_excl_vat_cents: total_fee_cents, vat_rate: "exempt",
      invoice_date: date, payment_type: "other", status: "paid", payment_date: date
    )
    tx.reconcile_with!(expense)
    tx
  end

  # Le compte de trésorerie Stripe du hub (créé à la demande, façon CashAccount.caisse_for).
  def account_for(hub)
    hub.cash_accounts.find_or_create_by!(name: ACCOUNT_NAME) { |a| a.kind = "bank" }
  end

  # Un seul compte Stripe live aujourd'hui → il appartient au hub qui possède déjà le
  # compte « Stripe », sinon au premier hub (Semisto). Contrainte documentée : les
  # événements payout/refund n'ont pas de contexte hub côté Stripe.
  def default_hub
    CashAccount.find_by(name: ACCOUNT_NAME)&.hub || Hub.order(:id).first
  end

  def hub_for(payment)
    payable = payment.payable
    case payable
    when MembershipFee, MarketplaceOrder, GiftVoucher then payable.hub
    else payable.try(:contact)&.hub || default_hub
    end
  end

  # La personne qui a payé, pour que la liste des recettes la nomme (colonne
  # Client) et que la recherche la trouve (2026-10-20). Depuis le 2026-10-21,
  # TOUT paiement Stripe a son contact — une cotisation aussi : on le retrouve
  # par l'e-mail du payeur (adresses secondaires comprises), et on le crée s'il
  # n'existe pas. Seulement un contact du hub de la recette : jamais de lien
  # inter-hubs. Ne lève jamais : sans contact, la recette s'écrit quand même.
  def payer_contact(payment, hub)
    payer_contact_existant(payment, hub) || creer_contact(hub, **payeur(payment))
  end

  # Le contact que le hub connaît déjà pour ce paiement, sans rien créer — ce que
  # la simulation du rattrapage affiche.
  def payer_contact_existant(payment, hub)
    contact = payment.participant&.contact || payment.payable.try(:contact)
    return contact if contact&.hub_id == hub.id

    p = payeur(payment)
    contact_par_email(hub, email: p[:email], member: p[:member])
  end

  # E-mail, nom et membre de celui qui paie, quel que soit le payable.
  def payeur(payment)
    member = payment.payable.member_enrollment&.member if payment.payable.is_a?(MembershipFee)
    member = payment.payable.buyer if payment.payable.is_a?(MarketplaceOrder)
    { email: payment.payer_email, nom: payment.payer_name, member: member }
  end

  def contact_par_email(hub, email:, member: nil)
    (member && hub.contacts.people.find_by(member_id: member.id)) || Contact.personne_par_email(hub, email)
  end

  # Une personne neuve au hub, à partir de ce que Stripe sait d'elle. Sans e-mail,
  # rien : on ne crée pas un contact qu'on ne saurait jamais retrouver.
  def creer_contact(hub, email:, nom: nil, member: nil)
    email = email.to_s.strip.downcase.presence or return nil
    prenom, nom_famille = nom.to_s.squish.split(" ", 2)
    hub.contacts.create!(kind: "person", first_name: prenom, last_name: nom_famille, email: email,
                         member: (member if member && !hub.contacts.exists?(member_id: member.id)))
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.warn("[StripeLedger] contact non créé pour #{email} : #{e.message}")
    nil
  end

  def payer_name(payment)
    payment.payer_name.presence || "Stripe" # #1176 (ISC-1104) — pièce comptable : casse civile
  end

  def tagged?(hub, tag)
    account_for(hub).transactions.exists?([ "memo LIKE ?", "%#{tag}%" ])
  end
end
