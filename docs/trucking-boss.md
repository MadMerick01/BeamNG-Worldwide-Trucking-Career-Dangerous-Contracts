# Trucking Boss — The Office

**Design proposal for online multiplayer only.** Players use career cash to bid from a phone or desktop browser on a share of another business’s next **72 hours** of freight earnings. Independent truckers and corporations qualify automatically. Drivers do no paperwork and keep their full delivery pay.

A Friday afternoon win runs until Monday afternoon, even if the investor closes the browser and leaves BeamNG. A busy weekend could pay for the investment. If the operator parks up, the investor could lose the entire purchase price.

## From the live map to the office

Add **Auctions**, **My Office** and **Investors** alongside the [live map](../site/index.html). Keep the existing dark panels, mint highlights and town-level location privacy.

| View | What players can do |
| --- | --- |
| Live map | Select a trucker or base to see recent freight earnings, active days, delivery count, corporation membership and any open auction. Use the existing territory replay to study expansion. |
| Auctions | Compare three cards side by side on desktop or stacked on mobile. Show the stake, projected dividend, current high bid, leader, bid count, countdown and next legal bid. Offer **Bid**, **Auto bid** and **Watch**. |
| My Office | See spendable cash, reserved funds, bids, active contracts, time remaining and dividends earned while away. Review outbid, win and expiry alerts. |
| Investors | Open any player’s public portfolio and compare all investors on one performance graph. |

Anyone can spectate. To bid, link the browser to a multiplayer career using a short-lived, single-use code generated in game. The player can revoke access later. Each server has its own market and balances.

## Three auctions at a time

Each slot runs a **30-minute auction**. Stagger the first closes by ten minutes, for example 12:00, 12:10 and 12:20. Start the next auction in a slot only after its current auction settles. An extension delays that slot alone. Never open a fourth auction.

Aim for one affordable, one mid-priced and one large investment. Rank by projected dividend so a productive solo driver can reach the top bracket. Rotate eligible businesses fairly. If a bracket is empty, borrow from another. If no eligible supply remains, show the next availability time. Unsold lots return to the rotation without creating a contract.

### Bidding and the final minute

1. Show the opening price until the first bid. A manual bid offers the displayed amount. An automatic bid authorises the server to compete up to a private maximum, even while the bidder is offline.
2. Reserve the full authorised amount against career cash. Reject bids that exceed available funds. Release a losing reservation immediately. A leading bidder can raise their maximum but cannot withdraw the standing bid.
3. With competing automatic bids, the highest maximum wins at one increment above the runner-up, capped at the winner’s maximum. Honour any higher standing manual price. Equal limits favour the first accepted bid.
4. A competing bid that raises the public price with less than **60 seconds** left restores **60 seconds**. Resolve automatic responses together and extend once per competitive action. Raising your own hidden limit, duplicate requests and rejected bids never extend the clock. Genuine competition can extend it repeatedly.
5. At the server deadline, reject late bids, charge the winner the final price once, release excess funds and start the 72-hour contract. No resale or ownership rights are included.

**Example.** With a $100 increment, Alex sets a $4,000 maximum. Sam offers $3,500 with 12 seconds left. Alex leads at $3,600 and the clock returns to 60 seconds. Sam can take the lead at $4,100. Neither player sees the other’s maximum.

## What pays a dividend?

Count only server-confirmed freight delivery pay earned during the contract, including the start instant and excluding expiry. Exclude prizes, transfers, sales and investment income. A stake pays after each eligible delivery. The purchase price leaves circulation and the server credits dividends separately. Track dividends issued minus auction payments to measure the effect on the economy.

- Attribute each delivery once, either to an independent driver or to their corporation. Never pay both on the same freight.
- Proposed membership rule: if a driver joins a corporation with solo contracts outstanding, stop issuing solo lots and keep their deliveries in the solo pool until the last contract expires. On leaving a corporation, future deliveries count independently. Explain changes in the business history.
- Block bids on yourself and your own corporation. Recheck eligibility at settlement. Exclude the investor’s own deliveries if they later join a business they hold.
- Keep contracts inside one season. Stop offering lots that cannot run for a full 72 hours. If extensions push a close past that cutoff, release all bids without charging anyone.

## Pricing and supply — open for balancing

Use the last seven complete days of eligible earnings, including inactive days, to estimate three days of income. Multiply by the offered percentage. Show the forecast and the freight pay needed to break even before confirmation. An opening price of 25% of forecast is a starting point for testing.

| Example at 1% | Affordable | Mid-priced | Large |
| --- | ---: | ---: | ---: |
| Average daily freight pay | $10,000 | $80,000 | $400,000 |
| Projected 72-hour dividend | $300 | $2,400 | $12,000 |
| Suggested opening bid | $75 | $600 | $3,000 |

A winning bid of $1,800 at 1% needs $180,000 of freight to break even. If the business earns $240,000, the investor clears $600. At $100,000, the investor loses $800.

**Auction supply is the main unresolved decision.** Three half-hour slots can close 144 times per day, or 432 times in 72 hours before extensions. With 20 businesses offering five 1% contracts each, only 100 contracts can run together. Selling every slot would exhaust that supply quickly.

Start simulations with a **5% combined cap per business** across active contracts and listed lots. Split that allowance into smaller stakes only if the resulting dividends are worthwhile. Never dilute an existing contract to fill a slot. Compare fewer meaningful lots against more frequent small lots using real server figures.

Before launch, measure active independents and corporations, daily freight pay, weekend activity, player cash and likely bidder numbers. Use those figures to set eligibility, share sizes, price bands and increments. Test limits of five active investments, one per business and two leading bids per investor. Count potential wins toward ownership limits.

## Public portfolio history

Show each investor’s holdings, prices paid, dividends received, expiry times and completed gains or losses. Keep maximum bids, cash reservations and watchlists private.

**Portfolio totals** opens one graph with a line for every investor. Sum each active contract’s purchase price multiplied by its fraction of time remaining. Label this as remaining cost, an estimate that reaches zero at expiry. Keep projected dividends separate. A second view shows cumulative dividends less purchase costs of expired contracts and the elapsed cost of active contracts.

Record hourly totals per investor and season, including zero when the last holding expires. Offer 24 hours, 7 days, 30 days and season views. Tap a line to isolate a player, compare rivals or restore everyone. Archive finished seasons.

## Server checks before release

The public stats feed supports browsing. Bids and payouts need an authenticated service sharing the authoritative multiplayer balance. Persist bids, reservations, deadlines, contracts and a transaction ledger. Reconcile offline credits on reconnect so an older game save cannot overwrite them.

Test simultaneous bids, tied limits, repeated final-minute challenges, spending reserved cash in the garage, a restart during settlement, duplicate delivery events, membership changes, inactive operators and season rollover. Verify that each auction charges once and each eligible delivery pays each contract once.
