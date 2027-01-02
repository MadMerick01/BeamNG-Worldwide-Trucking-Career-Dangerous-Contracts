# Trucking Boss — The Office

**Design proposal for online multiplayer only.** Players use career cash to bid from a phone or desktop browser on a share of another business’s next **72 hours** of freight earnings. Independent truckers and corporations qualify automatically. Drivers do no paperwork and keep their full delivery pay.

A Friday afternoon win runs until Monday afternoon, even if the investor closes the browser and leaves BeamNG. A busy weekend could pay for the investment. If the operator parks up, the investor could lose the entire purchase price.

## The office pages

The first version is **Trucking Boss Office v0.1**, and the office shows its version number. A **Trucking Boss** button at the right of the live map's top row swaps the map square for the office, the same size, with **Back to the map** to leave it. Everything stays inside that square.

Trucking Boss has five pages. Only one of them has a map, because a map on every page is confusing. It looks like a finance site rather than the live map: navy, white and one gold accent for auctions, with green for gains and red for losses. Keep the town-level location privacy.

Detail comes in layers: each page shows the few things a new player needs, and the rest opens on a click.

| Page | What players can do |
| --- | --- |
| Office | The first page, with no map, kept simple for new players. Three numbers (cash, invested now, paid back), one **Next step** telling the player what to do, a graph of their cash and a paid-against-paid-back bar for each share. Live auctions, the inbox, live deliveries and a short how-it-works list sit behind headings the player clicks to open. |
| Auction house | Compare the three live auctions. Show the stake, projected dividend, break-even freight, current high bid, leader, bid count, countdown and next legal bid. Offer **Bid**, **Auto bid** and **Watch**. |
| Scout map | The only map. Select a company to see recent freight earnings, active days, delivery count, whether it's driving now and any open auction. Reuse the [live map](../site/index.html) and its territory replay to study expansion. |
| Wholesale | Buy and sell shares in the fuel, power and goods wholesalers, long term (see below). A ticker of prices, a market board of all twelve holdings tinted by their 3-day change, and for the one picked a stock-style chart (line or candles, 3 or 30 days) with daily dividends, markers on the runs that moved it, its biggest runs and "leaving the window" alerts. |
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

The three auctions carry no size labels: each card shows its share, price and forecast, and the player decides what's worth it. Behind the scenes, aim one lot at about half a typical job, one at about one job and one at about three jobs (see **Shares sized to the trucker**), so there is always a real choice. Rotate eligible businesses fairly. If no business fits a target, use the nearest. If no eligible supply remains, show the next availability time. Unsold lots return to the rotation without creating a contract.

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
- **Cap each contract's dividends at three times its forecast.** A great week still pays well, but a driver can't team up with a friend who holds their share and drive flat out to hand them a huge win. Show the cap on the auction card.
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

### Shares sized to the trucker

A flat 1% is worth very different amounts: about $13,000 of a top earner's next three days on day one, but only $600 of a middling trucker's, which is less than a tenth of one delivery and not worth logging in for. So each auction sells whatever share of that trucker makes the forecast land on a target tied to the **typical job pay** at the time (the median freight payment in the ledger):

| Lot | Forecast aims at | Day one (typical job $7,000) | Last week (typical job $8,600) |
| --- | --- | ---: | ---: |
| One | About half a job | $3,500 | $4,300 |
| Two | About one job | $7,000 | $8,600 |
| Three | About three jobs | $21,000 | $25,800 |

The share is the target divided by 1% of the trucker's forecast three days, rounded, and kept between **1% and 10%**. The card shows the percentage.

**Example, day one.** A trucker who earns $1.4 million in three days: 1% is already $14,000, so the "three jobs" lot sells 1% or 2%. A trucker who earns $100,000 in three days: the "one job" lot sells 7%. A trucker who earns $35,000: 10%, the most allowed, forecasting about $3,500.

Because typical job pay only rises a little through the season, a good pick is always worth roughly a delivery or three, early or late. That keeps investing worth doing on day one and stops late-season stakes handing new players a huge bump, without a stake-growth table.

### Limits that protect new players

Investing must not give a player who joins late a jump ahead of their own progress:

- **Wealth cap:** reserved bids plus the purchase prices of active contracts may not exceed **25% of the investor's wealth**. Count potential wins toward it. A new player worth $10,000 can commit $2,500, so they can only win small lots.
- **Earned entry:** bidding opens after **10 deliveries in the current season, or in the last season for returning players**. A brand-new account can't bid on day one. Counting last season matters at the start: on Season 2's first day only one player had 10 deliveries, but nine had 10 or more in Season 1.
- **No licence gate:** with no size labels there is no large lot to gate. The wealth cap already keeps a new player to lots they can afford.

### Supply

Start simulations with a **combined cap of 20% per business** across active contracts and listed lots. Never dilute an existing contract to fill a slot. Rotate businesses fairly.

Before launch, measure active independents and corporations, daily freight pay, weekend activity, player cash and likely bidder numbers. Use those figures to tune the job targets, the 1% to 10% range, the wealth cap, the entry count, price bands and increments. Test limits of five active investments, one per business and two leading bids per investor.

### For the driver

Drivers who are invested in don't have to do anything. The game can tell them, as a compliment rather than a duty, for example "4 investors backed you this weekend". It never shows how much they stand to lose.

## Wholesalers

**Planned for v0.2.** The auctions are short bets on one trucker. The wholesalers are the long-term side: shares in three made-up companies that earn from the server's freight, which players can hold for weeks.

- **The fuel wholesaler** earns from every **fuel run** on the server.
- **The power supply company** earns from every **Power run**.
- **The goods wholesaler** earns from every **town job and long haul**: parts, bricks, grain, gravel, water and the towns' fuel, all as one.

There are thousands of real petrol stations, power plants and towns, far too many to auction one at a time with a handful of deliveries to each. So each company is split into four regions by where the run is delivered: **Oceania**, **the Americas**, **Europe**, and **Asia and Africa**. That makes twelve holdings, and the strategy is guessing which region's runs will be busiest. It follows where players really drive, without asking anyone to drive anywhere.

### How a share pays

- Each region's company pays its shareholders **2% of the pay** of every run delivered there, shared out at midnight for the day before. Like the auctions, this is new money from the server: drivers keep their full pay.
- Each region has **1,000 shares**. Example: drivers earn $3,000,000 from fuel runs in Oceania in 3 days, so $60,000 goes to its shareholders, $60 a share.
- Only freight counts. Dangerous contracts, off-road drops, special deliveries, time trials and Mayday Rescues don't.

### Buying and selling

- Everything runs on a **3-day cycle**, the same 72 hours as a trucker auction. The office buys and sells shares at **20 times the last 3 days' dividend a share**, worked out again every hour. With $60 a share in 3 days, a share costs $1,200. Busy days push the price up and quiet ones pull it down, so the price always lags the driving a little: buying before a region gets busy and selling before it goes quiet is the skill.
- **Selling pays the price back.** A share isn't used up like an auction contract: whenever you sell, the office pays that day's price, less the fee. Your return is the dividends plus the change in price. At a steady level the dividends come to about 5% of the price every 3 days, so a share held through a busy spell can gain on both.
- **A price floor:** a price never falls below **a quarter of its region's season average**, worked out from the season so far. Without it a region with no runs for 3 days would cost almost nothing, and one player could buy it up for pennies and lift it with a single run of their own.
- **At the end of the season the office buys every share back** at its last price, with no fee, and the dividends for the final day are paid with it. Nobody loses what they hold when the season rolls over, and every region starts the next season with all 1,000 shares for sale.
- A **2% fee** on each buy and sell keeps it a long-term holding, not something to flip every hour.
- When all 1,000 shares of a region are held, it shows **Sold out** until someone sells.
- The **25% wealth cap** covers wholesaler shares as well as auctions, and no investor may hold more than **250 shares** of one region.
- **Holding shares and driving the same runs yourself is allowed.** The dividend on your own runs is tiny (with 250 shares, half a percent of your own pay), but your driving also lifts the price. A big driver who holds 250 shares and sells at the peak earns roughly an extra 10% on their own runs. That's accepted as a reward for playing smart (MadMerick, 3 Jan), and it lifts every other holder of that region too.
- Wholesaler gains and losses count towards profit so far on the **investment leaderboard**.

### What the page shows

- **Ticker and market board:** every holding's price and 3-day change at a glance, with tags for the shares you hold, **Sold out**, **Floor** and **Drop due**.
- **Run markers:** the chart marks the runs that moved the price most in the last 3 days, with the company that drove them, so the market ties back to people on the server.
- **Leaving the window:** when a busy spell is about to drop out of a holding's 3 days, the page warns everyone how far the price would fall with no new runs. The maths is public, so this keeps it from being an edge for whoever works it out first.

### Open for balancing

- The price multiple (20 times 3 days), the 2% cut and the share count need tuning against real run figures before release.
- Rough pay per hour from the game's pay rules, with the same truck and load: town jobs 1×, fuel runs about 1.3 to 1.6×, Power runs about 1.6×. Fuel runs earn their extra with a tanker, a drive out to a depot and long steep roads. Power runs load in any town with cargo boxes, so they pay as well for less trouble; about 20% less pay would put them level.
- The goods wholesaler will see far more runs than the other two, because most players haul boxes in town, so its price may need a different multiple.
- **Already recording:** the game now tells the server whether each job was a fuel run, a Power run or goods, and the server keeps each day's pay and runs for every wholesaler and region. The live stats carry the last 3 days, so the real figures will be there to balance against before v0.2.

## Public portfolio history

Show each investor’s holdings, prices paid, dividends received, expiry times and completed gains or losses. Keep maximum bids, cash reservations and watchlists private.

**Latest trades** lists the newest trades on the server, by company: wholesale shares bought and sold (how many, which holding, at what price) and auction wins (what share, of which company, for how much). It shows the last 10, and opens to the last 30. It sits on the Wholesale page and behind a heading on the Office page, so players can see what others are doing. Bids that didn't win stay out of it.

**Portfolio totals** opens one graph with a line for every investor. Sum each active contract’s purchase price multiplied by its fraction of time remaining. Label this as remaining cost, an estimate that reaches zero at expiry. Keep projected dividends separate. A second view shows cumulative dividends less purchase costs of expired contracts and the elapsed cost of active contracts.

### Investment leaderboard

Rank investors for the season by **profit so far**: dividends received, minus the price of finished contracts and the used-up part of active ones. Don't rank by money spent or dividends alone, which would reward the richest bidder. With five investments and two leading bids at most, everyone holds the same number of shares, so the board rewards picking well and not overpaying. Each row lists the companies that investor has backed this season, so a pattern of backing one friend again and again is easy to see.

Record hourly totals per investor and season, including zero when the last holding expires. Offer 24 hours, 7 days, 30 days and season views. Tap a line to isolate a player, compare rivals or restore everyone. Archive finished seasons.

## Server checks before release

The public stats feed supports browsing. Bids and payouts need an authenticated service sharing the authoritative multiplayer balance. Persist bids, reservations, deadlines, contracts and a transaction ledger. Reconcile offline credits on reconnect so an older game save cannot overwrite them.

Test simultaneous bids, tied limits, repeated final-minute challenges, spending reserved cash in the garage, a restart during settlement, duplicate delivery events, membership changes, inactive operators and season rollover. Verify that each auction charges once and each eligible delivery pays each contract once.
