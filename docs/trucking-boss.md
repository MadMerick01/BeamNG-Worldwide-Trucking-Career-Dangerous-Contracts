# Trucking Boss — The Office

**Design proposal for online multiplayer only.** Players use career cash to bid from a phone or desktop browser on a share of another business’s next **72 hours** of freight earnings. Independent truckers and corporations qualify automatically. Drivers do no paperwork and keep their full delivery pay.

A Friday afternoon win runs until Monday afternoon, even if the investor closes the browser and leaves BeamNG. A busy weekend could pay for the investment. If the operator parks up, the investor could lose the entire purchase price.

## The office pages

The first version is **Trucking Boss Office v0.1**, and the office shows its version number. A **Trucking Boss** button at the right of the live map's top row swaps the map square for the office, the same size, with **Back to the map** to leave it. Everything stays inside that square.

Trucking Boss has four pages. Only one of them has a map, because a map on every page is confusing. It looks like a finance site rather than the live map: navy, white and one gold accent for auctions, with green for gains and red for losses. Keep the town-level location privacy.

Detail comes in layers: each page shows the few things a new player needs, and the rest opens on a click.

| Page | What players can do |
| --- | --- |
| Office | The first page, with no map, kept simple for new players. Three numbers (cash, invested now, paid back), one **Next step** telling the player what to do, a graph of their cash and a paid-against-paid-back bar for each share. Live auctions, the inbox, live deliveries and a short how-it-works list sit behind headings the player clicks to open. |
| Auction house | Compare the three live auctions. Show the stake, projected dividend, break-even freight, current high bid, leader, bid count, countdown and next legal bid. Offer **Bid**, **Auto bid** and **Watch**. |
| Scout map | The only map. Select a company to see recent freight earnings, active days, delivery count, whether it's driving now and any open auction. Reuse the [live map](../site/index.html) and its territory replay to study expansion. |
| Investors | A graph of profit so far for the leading investors and the player, over time, then a table of every investor's holdings, mix, paid, paid back and profit so far. Clicking a row picks out that investor on the graph. |

Anyone can spectate. To bid, link the browser to a multiplayer career using a short-lived, single-use code generated in game. The player can revoke access later. Each server has its own market and balances.

## Companies, not player names

Bidding on a person by name feels too personal, so Trucking Boss shows businesses as haulage companies.

- **Every career gets a company name** the first time it joins the server, made from two word lists: a first word from nature, animals or stone ("Glacier", "Condor", "Granite", with a few Australian ones) and a trucking word ("Freight", "Haulage", "Logistics"). The server keeps it for good, every season, whatever the player calls themselves in BeamMP. No two companies on a server share a first word while the list lasts.
- **The owner can rename it once a season** in the **Your company** box under **Your name** on the start page. Names are up to 28 characters, with letters, numbers, spaces and `& ' - .` only. The server refuses rude words, including ones disguised with numbers, dots or spaces, names that copy another company, and names that pretend to be MadMerick or an admin.
- **MadMerick can rename anyone's company** with `!company player: New Name` in chat, which doesn't use up the player's rename. `!company! player: New Name` skips the word filter for a real name it gets wrong.
- **"Group" is kept for corps.** A corp trades as its owner's company with "Group" in place of the trucking word, such as "Glacier Group". Members keep their own company names.
- **Auction cards, the scout map, alerts and the Investors page show company names.** Investors appear as their own companies too. The live page's Truckers list shows each company on a small line under the player's name.
- **The owner is one click away** on the company's register line, like a public company register. That keeps rivalries and lets players spot friends propping each other up, without putting a person's name on every card.

## Three auctions at a time

Each slot runs a **3-hour auction**. Stagger the slots by an hour, for example closing at 12:00, 13:00 and 14:00, so one auction closes every hour. Start the next auction in a slot only after its current auction settles. An extension delays that slot alone. Never open a fourth auction.

Three hours gives players time to see an outbid alert and come back, and it fits a server of 20 to 30 players: 24 closes a day, or 72 across one 72-hour contract. If the server grows, shorten the auctions.

Aim for one affordable, one mid-priced and one large investment. Rotate eligible businesses fairly. If a bracket is empty, borrow from another. If no eligible supply remains, show the next availability time. Unsold lots return to the rotation without creating a contract.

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

Use the last seven complete days of eligible earnings, including inactive days, to estimate three days of income. In the first week of a season, use the days so far. Multiply by the offered percentage. Show the forecast and the freight pay needed to break even before confirmation. An opening price of 25% of forecast is a starting point for testing.

### What the server pays out

Money on the server grows about thirty-fold between the start and the end of a season, so every price comes from each business's own recent earnings. Fixed prices would be far too high at the start or meaningless at the end. These figures come from the server's money ledger. "Money in" is every rise in a player's cash: mostly deliveries, but also sales and prizes, so freight pay alone is a little lower.

| | Season 2, first day | Season 1, last 7 days |
| --- | ---: | ---: |
| Typical payment | $7,000 to $10,000 | $8,600 |
| Best jobs | $18,000 to $28,000 | $200,000 to $280,000 |
| Top earners | DaRealAndy01 $443,000, hobostick $331,000 | xXmorsXx $3.6 million, JAGURS $2.9 million a week |
| Cash in hand | Middle player $13,800, richest $213,000 | Richest $12.8 million |

### Stake size grows through the season

A 1% stake in a top earner's next three days is worth about $10,000 to $13,000 on day one, nearly everything a typical player owns. By the last week the same stake is worth about $15,000 to players holding millions. So the offered percentage rises as the season goes on:

| Season weeks | 1–2 | 3–4 | 5–6 | 7–8 | 9 onward |
| --- | ---: | ---: | ---: | ---: | ---: |
| Stake per contract | 1% | 2% | 3% | 4% | 5% |

**Example, day one at 1%.** DaRealAndy01 took in about $443,000 on the first day, so three days forecast about $1.33 million and 1% is a $13,300 dividend. The opening bid is $3,300.

**Example, last week at 5%.** xXmorsXx took in $3.6 million in a week, so three days forecast about $1.55 million and 5% is a $77,000 dividend. The opening bid is $19,300.

### Limits that protect new players

Bigger late-season stakes must not give a player who joins late a jump ahead of their own progress:

- **Wealth cap:** reserved bids plus the purchase prices of active contracts may not exceed **25% of the investor's wealth**. Count potential wins toward it. A new player worth $10,000 can commit $2,500, so they can only win small lots. hobostick, worth $17 million, can commit millions, so late stakes still matter to the rich.
- **Earned entry:** bidding opens after **10 deliveries in the current season, or in the last season for returning players**. A brand-new account can't bid on day one. Counting last season matters at the start: on Season 2's first day only one player had 10 deliveries, but nine had 10 or more in Season 1.
- **Licence for the large bracket:** bidding on the large lot needs a **Light Rigid licence or higher**. On Season 2's first day only DaRealAndy01 and hobostick had one, so a higher gate would leave the large lot unsold early on. Revisit this with real figures.

### Supply

Start simulations with a **combined cap per business of three times the current stake size** across active contracts and listed lots, such as 3% in the first fortnight and 15% from week 9. Never dilute an existing contract to fill a slot. Rotate businesses fairly and rank them by projected dividend so a productive solo driver can reach the top bracket.

Before launch, measure active independents and corporations, daily freight pay, weekend activity, player cash and likely bidder numbers. Use those figures to tune the stake sizes, the wealth cap, the entry count, price bands and increments. Test limits of five active investments, one per business and two leading bids per investor.

### For the driver

Drivers who are invested in don't have to do anything. The game can tell them, as a compliment rather than a duty, for example "4 investors backed you this weekend". It never shows how much they stand to lose.

## Public portfolio history

Show each investor’s holdings, prices paid, dividends received, expiry times and completed gains or losses. Keep maximum bids, cash reservations and watchlists private.

**Portfolio totals** opens one graph with a line for every investor. Sum each active contract’s purchase price multiplied by its fraction of time remaining. Label this as remaining cost, an estimate that reaches zero at expiry. Keep projected dividends separate. A second view shows cumulative dividends less purchase costs of expired contracts and the elapsed cost of active contracts.

Record hourly totals per investor and season, including zero when the last holding expires. Offer 24 hours, 7 days, 30 days and season views. Tap a line to isolate a player, compare rivals or restore everyone. Archive finished seasons.

## Server checks before release

The public stats feed supports browsing. Bids and payouts need an authenticated service sharing the authoritative multiplayer balance. Persist bids, reservations, deadlines, contracts and a transaction ledger. Reconcile offline credits on reconnect so an older game save cannot overwrite them.

Test simultaneous bids, tied limits, repeated final-minute challenges, spending reserved cash in the garage, a restart during settlement, duplicate delivery events, membership changes, inactive operators and season rollover. Verify that each auction charges once and each eligible delivery pays each contract once.
