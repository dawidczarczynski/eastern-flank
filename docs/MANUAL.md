# Eastern Flank – Player's Manual

> This manual covers the game **as it plays today** (an early prototype). It is updated whenever a rule, unit or control changes.

## 1. Overview

Eastern Flank is a turn-based tactical battle on real ground: units stand and move anywhere, and distances are metres. The battles are **Poland** (blue) against **Russia** (red): you choose which side you command, and the computer plays the other. (In the Polish version of the game the sides are called "Polska" and "Rosja".)

The two sides field different, real-world equipment with its own stats: Poland has fewer but stronger units, Russia has more of them. Both sides follow exactly the same rules. You and the opponent take turns moving and attacking.

**Goal:** every battle has its own victory conditions and may have a turn limit (see section 8). Destroying every enemy unit always wins. Battles are also about taking and holding marked places within a turn limit.

The game opens in a main menu, where you continue or start a campaign, set up a single battle (**Skirmish**, section 12e), build brigades, look at the units or change the settings (see section 12).

## 2. The battle

- There are two ways to fight a battle: a **Skirmish**, a single battle with your own brigade (section 12e), and a battle of the campaign, which starts when formations meet on the operational map (see **Contact** in section 12b).
- The map is a piece of real ground of about **10 × 7.5 km**.
- The forces are your brigade and the enemy's in a Skirmish, and the companies of the two formations in the campaign. Before the first turn you place your units yourself (see Deployment).
- Battles differ in **time of day and weather**: storm clouds at sunset, haze, a clear day, a morning after rain or a brown dusk. This changes only the picture, never a rule. It stays the same for the whole battle. In a Skirmish it is picked at random, and **Fight again** may bring another one; in the campaign it follows the turn (section 12b, **Turns**).

### Deployment

Every battle, whether a Skirmish or one of the operation, opens with the **deployment**: before the first turn you place your units on your side of the map. Your units are not on the map yet, and the enemy stays hidden until the battle starts. The top of the screen says how many are still to place, with a line that fills up as you place them, and your mission in one sentence when you have one.

- The outlined area (also on the minimap) is your deployment area: the whole map from the edge on your side up to a front line, which lies 300 m ahead of the foremost place your units were given, less where the enemy is near. When you defend, it reaches past the goals you hold. Its border shows through trees, and units and buildings that stand in it have a blue outline.
- **The list at the left** has a place for each of your platoons under the name of its vehicle: Rosomak, **1st platoon**, **2nd platoon** and so on. A bright place is still to be placed, the one with the light edge is in hand, and a faded one with a tick is on the map. With 10 units or fewer, or units without a platoon, each place in the list is a single unit.
- **Take a platoon** by clicking it in the list, or press **Tab** for the next one still to place.
- **Place it**: see-through copies of all its vehicles follow the cursor, in formation. **Left-click** the map to put the platoon down, or drag it straight from the list and let go over the map. The next platoon is then picked up for you.
- **Turn it**: hold **Shift**, press the left button on the place and drag, then release. Dragging without Shift moves the map as always.
- A vehicle that has no room in the formation (a tree, a house, water) stands on the nearest free place, and its copy shows you where. Only when a vehicle finds no place within 100 m is the platoon refused: the copies turn red, with the reason beside the cursor.
- **Move a whole platoon**: click its symbol on the map, its place in the list or its symbol on the minimap, then click the new place.
- **Move one vehicle**: click the vehicle itself on the map, then its new place. The rest of the platoon stays.
- **Right-click** or **Esc** puts back what is in hand. **Reset places** takes all your units off the map again.
- **Place the rest for me** places everything not placed yet. It does not move what you have already placed.
- **Start battle** (bottom right, or **Enter**) works only when everything is placed. It ends the deployment and shows the enemy.
- Placing a unit costs nothing and does not capture an objective. The computer does not use a deployment.

## 3. Turn structure

1. **One side moves first.** In a campaign battle it is Poland; in a Skirmish it is the attacker (in a Meet, you). During your turn you can give orders to all your units, in any order.
2. When you are done, end your turn. A line such as "Russia moves" appears under the time line and the enemy acts. Its moves and attacks are replayed as animations. Its units drive side by side at their real speed; **T** speeds them up and **Space** brings them to their destinations at once. Many shots are sped up: direct fire takes about 8 seconds together and artillery salvos about 15 seconds together. See Enemy turn in Screen.
3. Then it is your turn again, and the **turn number** goes up by one. "Your turn" appears under the time line.

At the start of a side's turn, all of its units get their full movement points back and may attack again. Points you don't use are not saved for later.

A battle with a turn limit ends after the side that moves second finishes its turn of the final turn; see section 8.

### Command points

A battle can limit how many units each side can command per turn. A Skirmish has **no limit**: every unit can act every turn, and so does every battle that starts from the operation (there the formation commander commands, not the staff – the command network limits your orders on the staff map instead, see Operation).

- In a limited battle a side gets **N command points** at the start of each of its turns (unused points are not saved).
- A unit's **first move or attack of the turn costs 1 point** – it "activates" the unit. Everything else that unit does this turn (further moves, its attack) is free.
- **Counterattacks never cost points.**
- With 0 points left, a unit that has not acted yet this turn can't move or attack; trying it shows "NO COMMAND POINTS LEFT THIS TURN". Units already activated keep acting normally.
- The points left are shown beside **End turn**, e.g. `Commands left: 1 of 2`.
- In a battle fought from the operational map the points come from the battle conditions (see Contact).

### Fire support

In a battle fought from the operational map each side has a number of fire-support missions (shown on the battle screen). A Skirmish has none (artillery is bought as units of the brigade), and then the button is hidden.

- The **Fire support** button (top left, key **F**) shows the missions left, e.g. `Fire support 2`. Pressing it makes it wait for a target: circles appear on the enemy companies you can call it on (no line of sight is needed; once the fog of war exists, only enemies you have spotted), each known enemy gets its hit chance or the reason why not, and a line under the time line says `Fire support … · Select a visible enemy company · Esc back`.
- **Left-click** an enemy company to aim: a card beside it shows the hit chance, the expected loss, that there is no return fire and how many missions are left afterwards. A second click on the same company, **Enter** or the card's **Fire** button calls the mission. **Esc**, **Back**, **right-click** or **F** cancels.
- One mission per turn. It costs no command point, the target does not counter-fire, and it needs a target your side can see.
- When no mission can be called, the button is greyed out. Hover it to see why: no missions left, or already used this turn.
- The battle result screen adds **Fire support used: n** when you used missions.

## 4. Units

| Unit | HP | Movement | Attack | Defense | Range | Look on the map |
|---|---|---|---|---|---|---|
| Mechanised Infantry Squad (Poland) | 10 | 3 | 4 | 3 | 500 m, max 750 m | a squad of soldiers |
| Motor Rifle Squad (Russia) | 10 | 3 | 4 | 3 | 500 m, max 750 m | a squad of soldiers |
| M1A2 SEPv3 Abrams (Poland) | 10 | 5 | 7 | 4 | 2.0 km, max 3.5 km | an Abrams tank |
| T-72B3 (Russia) | 8 | 5 | 6 | 4 | 2.0 km, max 3.0 km | a T-72 tank |
| Homar-K (Poland) | 6 | 3 | 6 | 1 | 70 km (whole map), min 750 m | a Homar-K truck with a turning rocket launcher |
| 9K57 Uragan (Russia) | 6 | 3 | 6 | 1 | 30 km (whole map), min 750 m | a BM-27 truck with sixteen rocket tubes over the cab |
| 2S19 Msta-S (Russia, Belarus) | 8 | 3 | 6 | 2 | 21.6 km, max 24.7 km, min 750 m | a tracked self-propelled howitzer with a long 152 mm gun in a turret |
| K9 Thunder (Poland) | 8 | 3 | 6 | 2 | 35 km (whole map), max 40 km, min 750 m | a tracked self-propelled howitzer with a long gun in a turret |

- **HP**: the unit's strength – how much damage it can take, and how many shots it fires (see Combat). Every unit is a company: a unit that has lost HP also fights worse, because it fires fewer shots. At 0 HP it is destroyed and removed from the map. HP doesn't come back.
- **Movement**: movement points per turn (see Movement).
- **Attack** / **Defense**: used in the damage calculation (see Combat).
- **Range**: how far away the unit can attack, in metres or kilometres. Out to the **effective range** the weapon hits at full chance; beyond it the hit chance falls steadily to half at the **maximum range**, the farthest it can fire at all (see Combat). Artillery (rocket and howitzer) also has a **minimum range** of 750 m and cannot fire at closer targets.

Roles in short: **infantry squads** are tough and slow but barely scratch a tank; **tanks** are fast, well armoured and hit hard – the Abrams is stronger and tougher than the T-72B3, which is why Russia brings more of them; **artillery** (rocket and howitzer) hits from a distance (it reaches the whole map, never targets closer than 750 m and needs no line of sight) but dies quickly if the enemy reaches it – the **K9 Thunder** is a tracked howitzer that fires a barrage of three heavy shells instead of a rocket salvo, hits as hard as the Homar-K and is tougher (8 HP, Defense 2). The two squads have the same stats.

Every unit has a **marker** above its ground point: the military sign of its class in a rectangle for your own units or a diamond for the enemy's (NATO is always blue and Russia's bloc red; the rectangle is always yours), with five dots for its strength: they go out from the right as the unit loses HP. Enemies always show their name beside the sign; your own units show it when you point at them or select them. A marker is always the same size on screen, however far or near the camera is. When markers of neighbouring units would overlap, they shift up one step so each stays readable. **Click a marker** to select that unit, or to aim at it when it is an enemy and one of your units is selected.

The units themselves wear their army's camouflage: Polish vehicles and soldiers in olive green, brown and black, Russian ones in green, near-black and sand. Lithuanian and Belarusian formations (the allied battalions that join the Suwałki operation) are the same units as Poland's and Russia's respectively, with the same camouflage and stats.

## 5. The map and terrain

| Terrain | Movement cost (points per 250 m) | Defense bonus |
|---|---|---|
| Plains | 1 | +0 |
| Forest | 2 | +1 |
| Hills | 2 | +2 |
| Water | impassable | – |
| Fields | 1 | +0 |
| Urban (villages) | 1 | +2 |
| Marsh | 2 | +0 |

- The **movement cost** is paid for the distance covered on that ground: one movement point drives 250 m over plains or 125 m through a forest.
- The **defense bonus** is added to the defense of a unit standing on that ground when it is hit.
- **Roads**: driving along a road costs **1 point per 250 m**, whatever the terrain beside it – a road through a forest or over a hill is as fast as open ground. It only counts *on* the road, and a road does not let you enter water.
- **Rivers**: crossing a river costs **1 point more**. There is no extra cost where a road crosses it – a bridge.
- Fields, villages, marshes, roads and rivers appear only on **real-terrain maps** (below).
- The ground also has an **elevation**, shown in metres in the line of facts over the ribbon (see Screen). It does not change movement or defense, but hills can block the line of sight (see Combat).

### Maps from real terrain

Battles are meant to be fought on the real ground of the eastern flank. A real-terrain map is built from open map data: forests, lakes and open ground come from OpenStreetMap, heights from the Copernicus elevation model. The terrain type is known for patches of about **250 m**; a battle map covers roughly 10 × 7.5 km.

- A patch takes the terrain that covers most of it: mostly lake → **water**, mostly forest → **forest**. Otherwise it is open ground, checked in this order: **urban** when buildings and yards cover at least a fifth of it, **marsh** when wetland covers at least a quarter, **hills** when the ground rises or falls 15 m or more within the patch, **fields** when farmland is the largest open cover, else **plains** (meadows and open ground the map data does not describe).
- Main roads and village streets count as **roads** (field and forest tracks do not); rivers, canals and named streams count as **rivers**. Wide rivers drawn as water areas are water.
- Town streets are drawn with sidewalks, cycle paths and parking; they have no effect on movement or cover.
- On a real-terrain map the line of facts shows the **real height above sea level** of the ground under the cursor. The 3D relief is drawn 1.5 × taller than reality so that hills read on screen, and every lake sits at the same water level.
- A Skirmish offers three places in north-east Poland: the Szurpiły Lakes, the Augustów Forest and the crossing at Kuźnica (section 12e).
- Map data © OpenStreetMap contributors (ODbL), elevation © DLR e.V. / Airbus Defence and Space, provided under Copernicus by the European Union and ESA. Full credits: `data/maps/CREDITS`.

## 6. Movement

- Choose one of your vehicles on the map and click any point it can reach (a whole platoon moves the same way, see Screen). The unit takes the cheapest way there, round lakes and other units, and ends exactly where you clicked. The cost is taken from its movement points: the metres covered × the cost of the ground, 1 point for 250 m of open ground.
- Movement points can be spent in parts, e.g. 2.5 of 3.
- A unit can move several times in one turn as long as it has points left.
- A unit cannot enter **water** and cannot stand on or drive through the ground of **any other unit**, friend or enemy (the circle under each unit).
- **A move can be interrupted**: it stops as soon as an enemy the unit could not see comes into sight, or an enemy that could not fire at it now can. You pay only for the part covered and may order the unit on; that costs no further command point. A Scoot that is interrupted ends there.
- Moving next to an enemy does not stop you; there are no zones of control.
- In a Skirmish a unit also cannot end its move in water, in a building, against trees or on a wreck (section 12e).
- **After a unit attacks, it can't move any more this turn.** Move first, then attack.

**Move** is the order in use as soon as you select a unit: the area it can reach is filled in pale blue with a light outline; it bends round lakes, other units and slow ground. Point at a reachable place to see, before you click:

- the track the unit would take, drawn as a white line that turns **red** where an enemy you know of would see the unit;
- the cost, in metres of open ground used out of the metres left, e.g. `310 m of 1250 m` (250 m for each movement point);
- the ground there and who sees the place, e.g. `Forest, cover +1, seen by T-72B3` or `Open field, out of sight`. This part appears a moment after the track.

A place the unit cannot reach gets a red circle and the reason, e.g. "Too far for this turn" or "Water, no way across". The cost includes roads and rivers: 750 m of road through a forest use the whole of a 3-point move (`750 m of 750 m`), and the way follows the road when that is cheaper.

## 7. Combat

### Attacking

- Any of your units can attack **one enemy unit per turn** that is within its reach: no farther than its maximum range and, for artillery (rocket or howitzer), no closer than its minimum range of 750 m.
- **Line of sight**: tanks and infantry (direct fire) need a clear line to the target. **Forests, built-up ground, hills and smoke block it**; units never do, and neither do plains, fields, marsh or water. Artillery (rocket and howitzer) fires over everything and ignores line of sight.
- **Range and hit chance**: out to its effective range a shot has its normal hit chance. Farther out the chance shrinks in proportion, down to **half** at the maximum range. For example an Abrams (effective 2.0 km, maximum 3.5 km) firing from 2.75 km has 75 % of its normal hit chance.
- You can attack without moving, or move first and then attack. Attacking ends the unit's movement for the turn.
- When a unit is selected, enemies it can attack right now have a circle round them. Hovering one turns the cursor into an amber crosshair and shows your hit chance beside it.
- **Attacking takes two steps.** Left-click an enemy (or press **2** for **Fire**) to **aim**: a forecast card appears beside the target, so you don't have to work out the odds below by hand. Then click the same target again, press **Enter** or the card's **Fire** button to shoot. **Back**, **Esc** or a right-click returns to Move without shooting. A single click never fires. See Fire in Screen.

### Damage

An attack is a roll of dice: you know the odds, never the exact result.

1. **Hit number** = attacker's Attack − (defender's Defense + defense bonus of the ground the defender stands on + the defender's position bonus, if the battle came from the operational map), but at least 1. The ground the attacker stands on doesn't matter.
2. The attacker fires **one shot per HP it has right now**. Each shot rolls a die with as many faces as the attacker's **full** HP (a d10 for the squads and the Abrams, a d8 for the T-72B3, a d6 for the rocket launchers).
3. A roll **at or below the hit number** is a hit. **Damage = number of hits.** The defender loses that many HP (it can't go below 0).

So the hit chance of each shot is the hit number out of the attacker's full HP – for example an Abrams with hit number 3 hits on 1–3 of a d10, 30 % per shot.

What this means:

- A unit at **full strength deals on average exactly the hit number** (the damage table below). A unit at half its HP fires half the shots and deals half as much on average.
- **An attack can deal 0 damage.** With a hit number of 1, about one attack in three misses completely (e.g. a squad attacking a tank). Such an attack plays out normally, the target just loses no HP; there is no separate "miss" message.
- An attack can never deal more damage than the attacker has HP (one hit per shot at most).
- A unit can only be destroyed in one attack if the attacker fires at least as many shots as the target has HP left, and the more the attacker has to spare, the likelier it is. Against a full squad even a full Abrams has only a tiny chance (all ten shots must hit: about 1 in 10,000); against a full rocket launcher (6 HP) on plains it succeeds 63 % of the time.

### Counterattack

If the defender **survives** and the attacker is **within the defender's own reach** (maximum range, minimum range and, for direct fire, line of sight, exactly as for an attack), the defender immediately hits back once, with the same roll (now the ground under the original attacker gives the defense bonus). It fires **only with the HP it has left after your attack**, so a defender you have hurt hits back weaker – striking first pays off.

- A counterattack doesn't use up the defender's attack or movement. A unit counterattacks **every** attack it survives, any number of times per turn.
- A counterattack never triggers another counterattack.
- A counterattack can destroy the attacker.
- A counterattack is shot at the same reduced hit chance as an attack from that distance. Infantry and tanks can't hit back at artillery that fires from beyond their maximum range or from a place they can't see.
- Artillery (rocket or howitzer) can't counterattack a target closer than 750 m (its minimum range); anything that attacks it from farther away is answered, sight or no sight.

### Unit orders

Besides moving and attacking, a unit can be given an **order**. You give orders from the **order arc** that stands beside your selected unit, or with the keys **3–5** – see Orders in Screen. The opponent uses some of them too (see The opponent). An order counts as the unit's action of the turn, exactly like an attack: after an order the unit can't attack, after an attack it can't give an order, and it can't move any more that turn (it may move first and then give the order). It costs a command point like an attack.

- **Dig in** (infantry and tanks): the unit entrenches where it stands for **+2 Defense**, on top of the terrain bonus, until it moves.
- **Blind fire** (every unit): a shot at an enemy **without needing to see it** – 250 to 500 m for tanks and infantry, 750 m to 1.5 km for rocket and howitzer artillery – with **−1 Attack**. The enemy counterattacks by the normal rules (a direct-fire unit that can't see your unit can't hit back).
- **Smoke screen** (tanks only): the tank lays a smoke cloud of 125 m radius at a point 250 to 500 m away. Until the start of your next turn the cloud blocks direct-fire line of sight *through* it for both sides (a unit standing in it can still see and be seen); artillery ignores it.
- **Ambush** (infantry only): the squad lies in wait. While it waits, its **counterattacks get +1 Attack** (a squad with Attack 4 hits back as if it had Attack 5; the forecast's return fire shows this). And the first enemy unit that **ends its move** within 260 m of it, in its sight, is hit at once by a **free strike**: a normal attack with the squad's HP, without a counterattack. The strike is the ambush's only shot – after it the ambush is over. An enemy that only passes by is not hit. If several of your squads wait near the place where the enemy stops, each one strikes in turn; once the enemy is destroyed the rest keep waiting. A free strike costs no command point and does not use the squad's action. The ambush ends when the squad strikes, when it moves, or at the start of your next turn, so it covers the enemy's turn only. A dug-in squad stays dug in while it waits in ambush.
- **Scoot** (rocket artillery only): after the launcher **has fired** this turn (an attack or a blind shot), it can relocate along a path that costs at most **2 movement points** – 500 m of open ground, or 250 m of forest or hills – to free ground, once per turn. This costs no second action and no command point; afterwards the launcher can't move again that turn. It counts as a move: it ends a Dig in, it takes an objective it stops in, and it can run into an enemy ambush.

### Worked examples

Your Abrams (Attack 7, Defense 4, on plains) attacks an enemy T-72B3 (Attack 6, Defense 4) on **plains** (+0).

1. Your hit number: 7 − (4 + 0) = **3**. Your Abrams fires 10 shots with a d10, each hitting on 1–3 (30 %). On average **3** damage, usually 1 to 5 (only about 3 % of attacks miss completely); the T-72B3 goes from 8 HP to about 5.
2. If the T-72B3 survives (it almost always does), it hits back, because your Abrams, 250 m away, is well within its range: hit number 6 − (4 + 0) = **2** on a d8 (25 % per shot), one shot per HP it has left. With about 5 HP left that is **1.25** damage on average; about a quarter of the time it doesn't hit at all.
3. The forecast card sums this up as `30 % hit`, `Distance 250 m`, `Expected loss 3.0 of 8`, `Return fire 25 %, loss 1.3`.

Your Abrams attacks an enemy Motor Rifle Squad (Attack 4, Defense 3) standing in a **forest** (+1).

1. Your hit number: 7 − (3 + 1) = **3**: on average **3** damage, usually 1 to 5. The squad goes from 10 HP to about 7.
2. The squad hits back: 4 − (4 + 0) = 0, raised to the minimum hit number of **1**, so each of its remaining shots hits on a 1 of a d10. On average **0.7** damage to your Abrams; about half the time nothing.

The same attack on a squad standing on plains would deal 4 damage on average, on hills only 2. Attacking units in good terrain is costly.

Your Homar-K (Attack 6) fires at the Uragan (Defense 1) on plains from 1.5 km away (inside both ranges and past the 750 m minimum): hit number 6 − (1 + 0) = **5**, six shots with a d6, each hitting on 1–5. On average **5** damage, usually 4 to 6, and a 33 % chance that all six hit and the Uragan is destroyed. Otherwise the Uragan, which also ignores sight, hits back with its remaining HP, about 0.8 damage on average. Forecast card: `83 % hit`, `Distance 1.50 km`, `Expected loss 5.0 of 6`, `Destroyed 33 %`, `Return fire 83 %, loss 0.8`.

Your Abrams (full strength) fires at an enemy T-72B3 on plains from 2.5 km away, in a clear line of sight. That is 500 m beyond its effective range of 2.0 km, a third of the way to its maximum of 3.5 km: the hit chance loses a third of the half it can lose and is multiplied by 0.83, so 30 % per shot becomes 25 % and the average damage about **2.5** instead of 3. The forecast card shows `25 % hit`. The T-72B3 (effective 2.0 km, maximum 3.0 km) also hits back at 0.75 of its normal chance. At 3.5 km the Abrams would hit at only half its normal chance (`15 % hit`), and beyond that it can't fire at all.

### Damage table

The hit number of the attacker against the defender, depending on the ground under the defender (plains / forest / hills). It is also the **average damage of a full-strength attacker**; a weakened attacker deals the same share of it as the share of HP it has left (an Abrams at 5 of 10 HP: half). The two squads have the same stats, and so do the two tanks' Defense and the two rocket launchers' Attack and Defense, so they share a row or column:

| Attacker → Defender | Infantry squad (Def 3) | Abrams / T-72B3 (Def 4) | Homar-K / Uragan (Def 1) |
|---|---|---|---|
| Infantry squad (Attack 4) | 1 / 1 / 1 | 1 / 1 / 1 | 3 / 2 / 1 |
| M1A2 SEPv3 Abrams (Attack 7) | 4 / 3 / 2 | 3 / 2 / 1 | 6 / 5 / 4 |
| T-72B3 (Attack 6) | 3 / 2 / 1 | 2 / 1 / 1 | 5 / 4 / 3 |
| Homar-K / Uragan (Attack 6) | 3 / 2 / 1 | 2 / 1 / 1 | 5 / 4 / 3 |
| K9 Thunder / 2S19 Msta-S (Attack 5) | 2 / 1 / 1 | 1 / 1 / 1 | 4 / 3 / 2 |

The K9 Thunder has Defense 2, so attackers hit it one point softer than a Homar-K (Defense 1) on plains – for example the Homar-K deals it 4 on plains, an Abrams 5, a T-72B3 4, a squad 2.

The spread around the average, for a full-strength attacker:

- Most attacks (8 in 10) land within about 2 of the average: an average of 4 means usually 2–6, an average of 1 usually 0–2.
- An entry of **1** deals nothing in about one attack in three; an entry of **2** in about one in ten; an entry of 3 or more only rarely (3 % or less).

Remember that a unit's HP differ too: the Abrams and the squads have 10 HP, the T-72B3 8 and the rocket launchers 6. A full Abrams destroys a full rocket launcher on plains in one attack 63 % of the time (in forest about 38 %, on hills about 17 %).

## 8. Victory and defeat

Each battle sets its own victory conditions and, optionally, a turn limit. A Skirmish takes them from the chosen mission (section 12e); battles fought from the operational map set their own objectives and turn limit (see Contact).

### Ways to win

- **Eliminate the enemy**: as soon as one side has no units left, the other side wins at once. This can also happen through a counterattack. Every battle has this condition for both sides.
- **Take the objectives**: if, when you **end your own turn**, one of your units stands in **every** objective of the condition, and no enemy unit stands in any of them, you win at once. It has to be all of them at the same moment, and it is checked only at the end of your own turn – not during it and not during the enemy's turn.
- **Hold the objectives**: when the turn limit is reached, a side whose condition is to hold the objectives wins if it **holds** all of them at that moment (see "Holding an objective" below). Nobody needs to be standing in them.
- **Hold more objectives**: when the turn limit is reached, the side that holds more of the objectives than the other wins; an equal number is a draw. This is the Skirmish mission Meet.
- **Destroy a share of the enemy**: a battle can also be won at once by destroying a set share of the enemy's starting total HP (e.g. half). A battle uses it only when its conditions say so.

### Holding an objective

- An objective is a circle of 125 m radius on the ground, **held** by one side or by nobody. At the start the battle decides who holds it.
- An objective changes hands when a unit **ends a move** with its centre inside the circle. Driving through on the way somewhere else does not capture it, and neither does attacking a unit standing in it.
- In a battle of single vehicles many units can share a circle. There you take it only when **no enemy is left inside**: when your unit ends a move in it, or at the end of your turn if the last defender has been destroyed while your unit was already there.
- It stays with the last side that ended a move in it, even after that unit moves away or is destroyed, until an enemy unit ends a move there.
- Holding and standing in are different: "take" needs your units standing in the circles at the end of your turn; "hold" only needs them to be yours when the turn limit runs out.

### Turn limit and draws

- With a turn limit, the battle ends when the side that moves second finishes its turn of the final turn. The side that moves first therefore gets its last turn first.
- At that moment, if exactly one side meets its hold condition (or, in a Meet, holds more objectives), it wins. Otherwise the battle is a **draw**.
- A battle without a turn limit can't end in a draw.

### The end of the battle

The **result screen** appears over the blurred map. It says **Victory**, **Defeat** or **Draw** and why, with the turn:

| Why | Your victory | Your defeat |
|---|---|---|
| All units of a side destroyed | Every enemy unit was destroyed by turn n. | All your units were destroyed by turn n. |
| A share of a side destroyed | The enemy lost too many units on turn n. | You lost too many units on turn n. |
| Objectives taken | You took the goals on turn n. | The enemy took the goals on turn n. |
| Turn limit | Time ran out on turn n and you held the goals. | Time ran out on turn n. |
| Turn limit, more goals (Meet) | Time ran out on turn n and you held more goals. | Time ran out on turn n and the enemy held more goals. |

A draw reads "Time ran out on turn n with no winner."

Below that, for both sides (yours first):

- the side's units, with the lost ones pale, and **n of m units left**;
- a bar and **Strength left: n %**;
- in a campaign battle, who **Holds the field** and who **Retreats**.

A chart at the bottom shows the **Strength lost in each turn** by you and by the enemy.

- After a Skirmish choose:
  - **Fight again**: the same choices and the same two brigades from the start, with the deployment; the dice are new;
  - **Change setup**: back to the main menu, on the **Skirmish** page;
  - **Main menu**.
- After a campaign battle there is one button, **Back to the map** (or **Enter**).
- An attack that ends the battle is not answered by a counterattack.
- Once the battle is over no more orders are accepted.

## 9. The opponent

The other side is played by a simple computer opponent that follows the same rules as you. Each turn, every one of its units moves towards the nearest of your units and then attacks, if any of your units is in its range. It picks the attack with the best expected result: the average damage it deals, plus a bonus for the chance to destroy the target, minus the average damage it expects to take back in the counterattack. If two attacks are equally good, it attacks the unit with fewer HP. It always attacks when it can, even when the counterattack is expected to hurt more. Its artillery stays behind the front line and moves only to bring a target into range or to get out of the reach of your fire.

In a battle with objectives it also minds them: a unit standing in one stays there (it still attacks whatever it can reach), and a unit whose nearest objective without one of its side's units in it is no farther away than your nearest unit heads for that objective instead of for you.

In a battle with command points it spends its points on its most valuable actions first: attacks (above all ones whose average damage would destroy a unit) before moves.

It also gives orders (see Unit orders). An infantry squad or tank standing in an objective that its side holds, which has not attacked this turn, **digs in**; a squad that is already dug in there lies in **ambush** every turn it doesn't attack – so be careful about stopping near an enemy squad in an objective. A rocket launcher that has fired from within the maximum range of one of your units **scoots** away from your nearest unit, as far as 2 movement points allow. These orders are given after all its units have moved and fired, so with command points they only use the points left over. It doesn't use the other orders.

## 10. Screen

In the battle, Poland (NATO) is always blue and Russia always red.

- **Time line** (top centre): the turn (e.g. `Turn 3 of 8`, or `Turn 3` without a turn limit), the two sides' names, a step for each turn with the current one marked, and the goals as dots in the colour of the side that holds them. Events to come are written in amber: **Last turn**, and **Smoke clears** for your own smoke. Messages, the line of an order that waits for a target and, in a campaign battle, your mission appear under the time line.
- **Buttons** (top left): **Menu**, and under it **Fire support** (when you have missions), **Goals** (key **O**) and **Start view** (Home). A battle can't be saved, so there is no Save button. During the deployment **Start view** and **Fire support** are hidden. Hover a button for a short description and its key.
  - **Menu** (also Esc with nothing selected) opens the pause (see below). Hover **Menu** to see the operation's name.
- **Pause**: a small panel under **Menu**; the map behind it darkens, and the camera and the other keys are held.
  - **Resume** (Esc, or **Menu** again) returns to the battle.
  - **Settings** opens beside the panel: **Full screen**, **HUD size**, **Sound**, **Volume**, **Music** and **Forest sound**. Language and graphics are set in the main menu.
  - **Leave the battle**: the panel says what you lose and asks once more, with **Yes, leave** or **Stay**. A campaign battle is finished automatically from the positions reached (current company strengths, turns already played) and its result goes to the operation. A Skirmish ends and you return to the main menu; it can't be continued later.
  - **Esc** closes the settings first, then the question, then the panel.
- **Battle ribbon** (bottom): all your platoons at once, and what to do next.
  - **Tiles** (middle): one for each platoon, under its vehicle and with its number. A tile never changes its place. It has a mark for each vehicle: full = can still act, outline = has acted, half as wide = damaged, a stroke = lost. An amber **crosshair** means that the platoon can hit an enemy now. A tile with a dashed edge is done for this turn.
  - **Click a tile** to take the whole platoon; the camera goes there if it is off the screen. Point at a tile to light up the platoon's symbol on the map. The ribbon always takes whole platoons; single vehicles are chosen on the map.
  - **Who takes your orders** (left end): the platoon's name, the strength of each vehicle under its number, the weapon and its range, and how far it can move (the shortest way left among its vehicles). Chosen vehicles are white. In a narrow window or with a big HUD the drawing, weapon and range are left out.
  - **Next** (key **Tab**) takes the next platoon that can still act and moves the camera there: first those that can fire, then the others. Over it stands how many are still to act and how many of them can fire, and in a battle with command points the commands left.
  - **Leave** (key **Space**) means "this platoon stays where it is": Next passes it by for this turn. It costs nothing, and you can still choose the platoon and give it an order.
  - **End turn** (key **Enter**) always works. It becomes the big button when nobody can act any more. The buttons are greyed out while animations play.
  - With 10 units or fewer, or for units without a platoon, a tile is one unit and its marks are its strength.
- **Line of facts** (just over the ribbon): what is under the cursor. While you point at an order in the order arc, it tells what that order does instead.
  - A unit: its name, strength, attack and defense and range. For your own units also the movement left and whether it can still act. An enemy is marked "enemy".
  - Ground: the terrain, height, movement cost, defense bonus and tags such as impassable, road or river. On ground with a **railway** (where a line crosses the battle map) it also names the line (main line, secondary line, siding / yard, light rail / tram, narrow gauge or dismantled), electrified, double track, a bridge, tunnel or embankment / cutting, and any station, halt or level crossing. The railway does not change movement or cover.
- **Minimap** (bottom right, over the ribbon): a north-up map of the ground, water, roads and buildings.
  - It is framed on the units and goals. The **M** button in its corner, or the **M** key, shows the whole map in a bigger size, with the goals named; press again to go back.
  - Your units are rectangles and the enemy's are diamonds. The chosen units are white with a ring. Goals are circles in the holder's colour.
  - The white outline shows the part of the map on screen. A scale shows 1 km.
  - **Click a unit** to go to it; your own platoon is also taken. **Click the ground** to move the camera there; **drag** to move the view. The **mouse wheel** zooms one step. The **N** arrow turns the camera north. The row above the minimap shows how far the camera is from the point it looks at, between the farthest view (left) and the closest (right); **−**, **+** and dragging the mark change it.
- **Enemy turn**: the screen edges turn red, and the time line says that the enemy side is moving.
  - The ribbon slides away. The minimap, the line of facts and the buttons under **Menu** are hidden.
  - What the enemy does is written on the map where it happens (who was hit, and a line from the shooter if known) and in at most two lines at the bottom left.
  - When your turn starts, up to two lines sum up the enemy turn: your units destroyed or hit, goals taken and enemy units destroyed. They stay until your first move or attack.
- **Choosing who takes the order**:
  - **A whole platoon**: click its symbol on the map or the minimap, its tile in the ribbon, or press **Tab**.
  - **One vehicle**: click the vehicle itself on the map.
  - **Several vehicles**: **Shift + click** on the map adds a vehicle of the same platoon or takes it out. Small numbers show which ones are chosen.
  - **Everything in a box**: hold **Shift** and drag with the left button. All your vehicles whose place on the ground is in the box are chosen, also those of several platoons: their tiles light up together and the left end says how many platoons and vehicles take the order. Shift + click then adds or takes out any vehicle. An empty box changes nothing. An order costs one command for each platoon in it.
  - **Esc** or **right-click** goes back: from vehicles to their whole platoon, then to nothing chosen. From several platoons it goes straight to nothing.
- **Orders to a platoon** (or several chosen vehicles): a single click gives the order. It goes only to vehicles that can still carry it out; the others are left alone.
  - **Move**: point at the ground. Circles show where each vehicle will stand, in their present layout, with a dashed line to each. The words at the cursor say how many go there, how many **step aside** to the nearest free place and how many stop on the way because it is too far. Click to send them.
  - **Fire**: point at an enemy, or at the symbol of an enemy platoon. A line runs from every vehicle that will fire, and the words say how many fire and why the others do not (e.g. `Out of range: 4`). Click to fire. Those that could not fire can still move.
  - When the order costs more than one command, the cost stands in the same words.
- **Orders to one vehicle**: choosing a single vehicle during your turn shows an arc of five orders beside it, each with its key:

  | Key | Order | What a click or the key does |
  |---|---|---|
  | 1 | Move | the order in use as soon as you choose a vehicle (see Movement) |
  | 2 | Fire | aims at the nearest enemy the unit can hit (see Fire) |
  | 3 | **Smoke screen** (tanks), **Ambush** (infantry), **Scoot** (rocket artillery; self-propelled howitzers show it dimmed) | Smoke screen and Scoot wait for a place on the map; Ambush happens at once |
  | 4 | Dig in | happens at once |
  | 5 | Blind fire | waits for an enemy |

  - What the orders do is described in Unit orders. An order you can't give right now is dimmed, with the reason in small type under its name (e.g. "Already dug in", "Fire first", "No enemy in range", "No enemy in sight", "No movement left", "No commands left"); clicking it or pressing its key only shows the reason.
  - While you point at an order, the line of facts says what it does, its range and other numbers, and `Costs 1 command` when it would spend a command point.
  - The arc stands there while Move is in use. It hides while another order waits for its target, and when the unit is off the screen; the keys 1–5 still work.
- **An order that waits for a target** (Fire, Blind fire, Smoke screen, Scoot): one line under the time line names it, e.g. `Blind fire · Select an enemy in range · Esc back`. **Esc** or a right-click (and the card's **Back** button) goes one step back to Move without giving the order. **Enter** never ends your turn meanwhile. A right-drag still rotates the camera.
- **Fire**: **left-click an enemy** while Move is in use, or press **2**. Key 2 picks the nearest enemy the unit can hit (the camera goes there if it is off the screen); left-click another enemy to aim at it instead. After key 2, Enter or the **Fire** button fires at once, but with the mouse it takes two clicks: the first one only takes the target over. A single click never fires.
  - The hit chance is drawn as a ring round the target, with an arc from your unit to it.
  - A card beside the target shows the chance of each shot to hit as its heading (e.g. `30 % hit`), then **Target**, **Distance**, **Expected loss** (e.g. `3.0 of 8`, the average damage and the HP the target has now), **Destroyed** (the chance to destroy it outright; left out below 0.5 %) and **Return fire** (the enemy's hit chance per shot and your average loss, e.g. `25 %, loss 1.3`, or `none`). The numbers follow the dice rules in Combat.
  - **Fire**: click the same target again, press **Enter** or the card's **Fire** button. The unit then returns to Move.
  - You can aim at an enemy you can't hit: the card says why instead (e.g. "Out of range", with the weapon's range, "Too close", "No line of sight", "Already acted") and has no Fire button. Without line of sight the map marks the place where the line is blocked: **Blocked by forest**, **buildings**, **a hill** or **smoke**.
  - While Fire or Blind fire waits, the other known enemies show their hit chance or why they can't be hit (Blind fire lists only the ones it can hit, and the one you point at). While Move is in use, pointing at an enemy shows this for that one.
- **Blind fire**: press **5**, then left-click an enemy to aim. The same card and the same confirmation as for Fire. A blue band round the unit shows the shortest and longest range, with a circle on every enemy it can hit.
- **Smoke screen**: a blue band shows where the cloud may go. A circle the size of the cloud follows the cursor, red where it can't be laid, with the distance. Left-click to aim: a card shows **Distance**, **Width** (250 m) and **Clears** (your next turn). Click the same place again, press **Enter** or **Lay smoke** to lay it; click elsewhere to aim again.
- **Scoot**: the area within 2 movement points is filled, and the track and its cost show at the cursor as for a move. **One** left-click drives there.
- **Dig in** and **Ambush** take no target and happen at once.
- **Unit marks**: a circle on the ground round every unit, in its side's colour, is the ground it takes up; the small wedge on it shows where the unit faces. The selected unit's circle is brighter and thicker, a unit that is done for the turn has a faint one.
- **Selection**: selecting a unit fills the area it can reach in pale blue (while Move is in use). Ground inside it that the unit cannot reach (such as a lake) stays open, with its own outline.
- **Interrupted move**: when your unit stops short because an enemy comes into sight or can fire at it, a red cross marks the place for a few seconds with the reason: STOPPED: ENEMY IN SIGHT or STOPPED: IN ENEMY RANGE.
- **Beyond the map edge**: the land around the map (a little greyer and paler, with trees except on LOW graphics) is scenery only. You can't hover or click anything there, units can't go there, and the camera can't be panned off the map.
- **Roads and rivers** (real-terrain maps only): on the default scale roads are drawn as narrow gravel roads (a 5 m carriageway with two darker wheel ruts and grassy-earth verges that fade into the ground; they never get thinner than about a pixel and a half on screen, so they stay visible when zoomed out) in smooth lines, without any roadside furniture. On the realistic (true-size) scale every road follows its real course from OpenStreetMap, and its look follows its class and surface: motorways and expressways are two separate asphalt carriageways with edge lines; main roads are wide asphalt (about 8.5 m) with a solid centre line, secondary and district roads 5 m of asphalt with a dashed centre line, village roads narrow asphalt (about 4.5 m) without markings – dark grey asphalt, lighter in the wheel paths, with darker patches and a gravel shoulder; field and forest tracks are about 3 m of beige-brown gravel or earth with two darker wheel ruts, some with a grassy middle, and ragged edges; footpaths are thin strips of worn earth. On this scale roads also carry furniture that depends on their class: guardrails and median barriers on expressways, noise screens beside built-up areas, road signs, street lights inside settlements, delineator posts, zebra crossings and edge lines; in towns, a four-way crossing of secondary roads gets a small roundabout (a grassy island with a curb, an asphalt ring and yield signs) and a four-way crossing where a main road meets a main or secondary road gets traffic lights on each arm. Where one road passes over another, the upper road crosses on a concrete bridge and climbs to it on grass embankments; carriageways side by side share one embankment, and the guardrails, lamps and signs stand on the raised road. It is purely visual and has no effect on movement or cover. Trees, bushes, grass and crops never stand on a road, its verge or its embankment; roadside avenues stand just beyond the verge. **Railways** (real-scale maps whose area has a railway, for example battles around Suwałki station) are drawn as a grey ballast bed with sleepers and two steel rails: single or double track, narrower beds for sidings, rails set in paving for trams, and only a strip of old grassy bed for dismantled lines. A railway keeps a gentle gradient, so it crosses dips on an embankment and rises in a cutting; it passes rivers and some roads on a concrete bridge, tunnels begin and end at a portal, and at a level crossing the road runs over the rails. Electrified lines carry masts and overhead wires (portals over double track); colour-light signals stand about 200 m before stations, level crossings and junctions; surfaced roads cross on rubber panels with raised barriers, warning lights and St Andrew's crosses, field tracks with crosses only; stations and halts have low platforms with a shelter, lamps and name signs where there is room beside the tracks; fences run along the line in settlements and boundary posts in open country. Railways are purely visual: they change neither movement nor cover. Rivers and lakes from real geography: each river is a strip of dark olive-teal water at its real width: the width OpenStreetMap measures where it has one, otherwise growing downstream with the length of river above it (about 2 m at a source, 5 m after 6 km, 9 m after 20 km), varying a little along the course and wider in bends; drainage ditches stay about 2 m and narrow out where they end; a tributary widens into its mouth where it meets a river or a lake, visible at every zoom level, following the real, smoothly curved course and falling gently downstream, with ripples drifting downstream (on low graphics quality the ripples stand still) and a wet, darker band along the banks; every lake is a flat, dark blue-green surface up to its real shore, where the ground meets it, and near wooded shores it mirrors the forest; ponds are green. A tributary joins the main river at the same water level, and rivers flow into and out of lakes at the lake's own level (a stream that ends at a lake reaches its shore, and one that leaves a lake starts from it). There is no painted strip along the banks any more: steep banks (30 degrees or more, such as the outside of a bend) show bare soil or clay, gentle banks stay grass, flat banks of shallow water look marshy, and sand shows only on the low inner side of a bend. A small grey bridge with railings marks every bridge of the real map and every place where a road crosses a river; it spans the whole water and its abutments, the deck stands above the surface, the road runs over it and there is no extra movement cost there (crossing the river anywhere else still costs +1). Trees, rocks and grass don't grow on them; along rivers there is a riparian belt of bushes, alders and willows whose edge toward the fields is smooth rather than blocky, and reeds in patches. Lake shores have reed belts standing in the shallow water, water lilies floating in sheltered bays, and alder carr (wet alder woodland) on flat, wet shores. All of this is decoration only. Fields are drawn as large straight strips of one crop each (150–400 m wide, up to over a kilometre long, parallel within a region) – muted olive and grey-green young cereal, maize, potatoes and beet, golden grain, pale stubble, brown ploughed soil and meadows – with faint rows and hedgerow strips between neighbours; nothing grows on the crops themselves (no trees, rocks or tall grass), only the hedgerows carry some trees and shrubs; a patch of ground counts as a field when most of it is, and forests, villages, marshes and water stay unpainted. Villages look like farmyards (gravel, bare soil and grass mixed), marshes wet and muddy. Marshes are also covered by dense stands of tall reeds with brown seed heads, and reeds grow in patches along river banks (not in villages) – they are only decoration (marsh rules stay: move 2, no defense bonus). (Houses in villages come later.)
- **Units in a forest**: zoom in close (about 300 m or less) on a unit that stands in a forest and the trees between the camera and the unit are not drawn, so you can see it: low stumps mark where they stand, and more light falls on the unit. They come back when you zoom out or look elsewhere. Only the picture changes: the forest still gives cover and blocks the line of sight.
- **Unit symbols**: one symbol on a short stem stands over each platoon – yours a rectangle, the enemy's a diamond, NATO blue and Russia red – with the sign of its type and five dots for the strength of the whole platoon. Of an enemy platoon only the vehicles you know of count. A unit without a platoon, and every unit in a battle with 10 units or fewer on a side, has its own symbol. The name stands beside enemy symbols, and beside your own while it is chosen or pointed at.
- **Objectives** (only in a battle that has them): each is a coloured circle on the ground, normally 125 m in radius – a unit that ends its move inside it takes the objective – with a small flag on a pole near the centre and its name, **Goal 1**, **Goal 2** and so on, above the flag (visible even over forest). Circle, flag and name are in the colour of the side that holds it (red for Russia, blue for Poland) and change colour when it is captured. A goal nobody holds (at the start of a Meet) is drawn in a neutral colour, also on the minimap and the time line.
- **Done units**: when nobody in a platoon can move or attack any more this turn, its symbol is dimmed. This includes units that have not acted once your command points run out.
- **Weapon range**: while **Fire** is in use, or you point at it in the order arc, circles are drawn round the selected unit: a bright one at its effective range, a paler one at its maximum range (both labelled with their distance), a dashed one at an artillery unit's minimum range and thin dashed rings every kilometre with their distance. For direct fire the ground it can see is lighter and ground it can't see (behind forest, buildings or hills) is dimmed; this shading appears a moment after the circles. With nothing selected, hovering any unit (yours or the enemy's) shows its range the same way. A target out of sight gets no crosshair; aim at it to see where the line is blocked (see Fire).
- **Ground marks**: tanks and the K9 howitzer leave dark tread marks and rocket artillery trucks thinner tyre marks behind them as they move, rocket strikes leave small craters and a scorched patch around the target, and a destroyed unit leaves a scorched patch where it stood. They are only decoration – they don't change movement or defense. Old marks fade away to make room for new ones (fewer are kept on LOW graphics).
- **Battlefield damage**: artillery and rocket fire leave lasting marks on the ground: scorched black earth and brown craters that get deeper where barrages land on the same spot, visible both up close and from far away. Grass, bushes and trees caught in a strike, or standing around a burnt-out vehicle, are charred black or gone, thinning out unevenly towards the edge of the hit area. A unit standing in a fresh crater settles into it. Unlike the tread and tyre marks above, which still fade away, this damage stays. It is look-only for now (no effect on movement, cover or defense), and a recorded match rebuilds the same damage when it is replayed.
- **Rocket salvos**: rocket artillery fires its full salvo, one rocket after another: 12 rockets for the Homar-K, 16 for the Uragan. The target's strength dots drop as the rockets land. Smoke hangs over the target for a few seconds (except on LOW graphics). The salvo is only for show: the damage is the same as for any other attack (see Combat). Its counterattacks are full salvos too. In the enemy turn most animations play much faster, but salvos are normally sped up to only 1.5× normal speed; when there are so many that they would take more than about 15 seconds together, they play faster still.
- **Tank fire**: before a tank fires – also when it fires back at an attacker – it turns its turret towards the target and raises or lowers its gun to it; as the shot lands, the barrel kicks back and a flash appears at the muzzle (the glow not on LOW graphics); then the turret turns back to the front. Purely visual.
- **Wrecks and smoke**: a destroyed vehicle (tank or rocket artillery truck) leaves a burnt-out wreck where it stood, on a wide patch of black burnt ground where no plants grow (rocks are blackened with soot), with its turret or launcher knocked askew, and a column of smoke rises from it. LOW graphics shows no smoke. It thins after the first turn start and stops after the third (each player's turn start counts), but the wreck stays. Destroyed infantry leave only the scorched patch, no wreck. Wrecks are scenery only: they don't block movement, give no cover, and can't be selected or attacked. A wreck fades away when a unit ends its move on top of it; a unit that only drives past leaves it standing. In a Skirmish a wreck does block standing: units can drive past it but not end a move or be placed on it (section 12e).

- **Graphics**: the game picks a graphics quality by itself when it starts; you can pick it in the main menu under Settings, Graphics. **HIGH** is the full picture – a storm-sunset light with real clouds, haze, sunlit air and fine shadows – and the choice on a computer with its own graphics card (on a Radeon RX 580 at 1920x1080 at least 45, mostly about 60 frames a second). **PERFORMANCE** shows the same land, towns and units in the same light, without the sunbeams in the air, the soft shade in corners and under crowns and the finest shadow detail; it is for weaker cards (60 frames a second on the RX 580) and the choice on graphics built into the processor. On software or compatibility rendering (for example a virtual machine or WSL without GPU) the game uses **LOW**: no grass or reeds, no trees, bushes or rocks (forests and other terrain show only by the ground colour), no shadows, and the 3D view rendered at half resolution, so the game stays playable. The chosen level is printed in the console as "Graphics quality: …". Bushes and shrubs grow along forest edges and clearings, hedges, field edges and roadsides, river banks and on heath, and are drawn up to about 600 m from the camera; grass blades, flowers, reeds and water lilies show near the camera, farther away the ground carries a grass-green tone. To force a level whatever the settings say, start the game with `--quality=low`, `--quality=performance` or `--quality=high` (for example `tools/run.sh --quality=low`, or `tools/run_windows.sh --quality=performance`).

## 11. Controls

| Action | Control |
|---|---|
| Take a whole platoon | Left-click its symbol (map or minimap) or its tile in the ribbon |
| Take the next platoon that can act | Tab, or Next |
| Take one vehicle | Left-click the vehicle on the map |
| Add or remove a vehicle of the same platoon | Shift + left-click it on the map |
| Take all vehicles in a box | Shift + left-drag on the map |
| Leave a platoon where it is this turn | Space, or Leave (while units move, Space brings them to their destinations) |
| Move the chosen vehicles | Left-click the ground; for one vehicle a point inside the pale blue area |
| Fire with a platoon or several vehicles | Left-click the enemy, once |
| Choose an order (one vehicle) | Click it in the arc beside the unit, or keys 1 Move · 2 Fire · 3 Smoke screen / Ambush / Scoot · 4 Dig in · 5 Blind fire |
| Aim at an enemy | Left-click it (Fire), or key 2; with key 5 (Blind fire) left-click it |
| Fire (or lay smoke) once aimed | Click the same target again, Enter, or the Fire / Lay smoke button |
| Scoot | Key 3, then one left-click |
| Go one step back | Esc, the Back button, or right-click |
| From vehicles back to the platoon, then to nothing chosen | Right-click or Esc while Move is in use |
| End turn | Enter (not while an order waits for its target), or End turn at the right end of the ribbon |
| Deployment: take a platoon | Click it in the list or its symbol on the map, or Tab for the next one |
| Deployment: take one vehicle | Click the vehicle on the map |
| Deployment: place / turn | Left-click the map, or drag from the list / Shift + left-drag |
| Deployment: put back what is in hand | Right-click or Esc |
| Deployment: start the battle | Enter, or Start battle (once everything is placed) |
| Fire support (when you have missions) | F, or the Fire support button (top left) |
| Mission and goals | O, the Goals button, or a click on the mission line |
| Pause | Menu (top left), or Esc with nothing selected; Esc again closes it |
| Result of a campaign battle: back to the map | Enter, or Back to the map |
| Movement speed ×1, ×4 or ×16 | T, or the row under the time line while units move (the game remembers it) |
| Bring all moving units to their destinations | Space, or **Skip** in the same row |
| Pan the camera | Left-drag, or W A S D / arrow keys |
| Rotate the camera | Right-drag, or Q / E |
| Zoom | Mouse wheel, or the row above the minimap: it shows how far the camera is, **−** and **+** zoom one step, and a click or drag on the line sets the distance (each notch changes the distance by 25 %, about 25 notches from furthest to closest; the closest view is 25 m and the furthest 6.5 km from the point you look at, looking towards the horizon and at least 2 m above the ground. The camera tilts toward the horizon as you zoom in and looks almost straight down when zoomed out; it never dips below the ground. Panning is slower the closer you are. A battle opens at about 1.9 km from the point you look at. Roads within about 1 km of the start view are there from the first frame; farther roads, and roads in a new area you move the camera to, fade in gently within the first seconds) |
| Tilt the camera | Ctrl + mouse wheel (wheel up tilts toward the horizon; does not zoom), hold R (toward the horizon) / F (toward top-down), or middle-drag up / down (drag down tilts toward top-down). Your tilt is added on top of the automatic zoom tilt, up to about 20° either way, and stays for the rest of the match; the camera never dips below the ground |
| Reset the view | Home (the camera smoothly returns to the start view of the battle: position, heading, distance and tilt) |
| Minimap | Click a unit to go to it; click or drag the ground to move the camera; wheel over it zooms; N arrow faces the camera north; M or the corner button switches between the units and the whole map |
- Clicks on ground you can't move to and enemies you can't attack are ignored.
- Units move at their real speed: vehicles at about 40 km/h (250 m in about 25 seconds), infantry at about 6 km/h. While your units are on their way you can give orders to the others. An order to fire waits until the unit has arrived.
- While shots are playing or the enemy is moving, clicks and keys (except camera controls, G, T and Space) are ignored, not queued.
- A battle in progress can't be saved, neither a Skirmish nor a campaign battle: **F5** does nothing there.

## 12. Main menu and units

The game opens in the main menu: the logo and the entries on the left, the map of the theatre slowly moving behind them (it is only a picture, not your campaign). At the start of the game the logo moves to its place first; any key or click skips that. An entry opens its page beside the menu, on the same screen; the chosen entry is highlighted. Use the mouse, or the up / down arrows and Enter; Enter also moves into the page and **Esc** closes it.

- **Continue** shows the saved campaign: its date and turn, your side, whether the road to Kaunas is open, when it was saved, the formations on the map and your units in the ribbon at the bottom. The **Continue** button on the page opens it (see **Saving** in section 12b). The entry is greyed out until you have saved a campaign.
- **Campaign** asks which side you lead and starts the operational map (section 12b).
- **Skirmish** sets up a single battle with your own brigade (section 12e). To get back to the menu from a battle, leave it from the pause, or use the buttons on the result screen (section 8).
- **Brigades** opens the brigade builder (section 12d).
- **Units** shows every unit in the game as a 3D model (below).
- **Settings**:
  - **Language**: English or Polski, at once. The choice is saved and used the next time you start the game.
  - **Graphics**: **Auto** (the game picks by itself), **Performance** (the same picture with simpler shadows and light, for a weaker graphics card) or **High** (the full picture, see section 10). It is saved and applies from the next battle you start; the line at the bottom says what the chosen level means.
  - **Full screen**: On by default; Off shows the game in a window. It changes at once and is saved.
  - **HUD size**: 100, 125 or 150 %. It makes the texts and buttons of the new-look screens larger, at once, and is saved.
  - **Moving background**: Off keeps the map behind the menu still and skips the start sequence. It is saved.
  - **Sound** switches all sound on or off; **Volume**, **Music** and **Forest sound** are sliders (0-100 %). They apply at once and are saved. See section 12a.
- **Quit** closes the game.

While a battle loads, the loading screen shows its name, your task, the progress with the name of the current step, and one hint.

**Units.** The ribbon at the bottom holds the units of both sides: NATO on the left in blue, Russia on the right in red. A unit without a finished 3D model is marked `(!)` and shown as a simple placeholder. The chosen unit stands on a disc in its real colours. Beside the menu are its name, its class and how it moves, its army (with buttons when more than one army fields it), its Attack, Armour, Speed, Hit points and Range (the full line, e.g. `2.0 km, max 3.0 km`; the Uragan `35 km (whole map), min 750 m`; infantry `500 m, max 750 m`), and the model's size in metres.

Below that are the animation buttons. Each unit only gets the ones it has:

| Button | Units | What it shows |
|---|---|---|
| Drive | vehicles | the unit drives on the spot, wheels or tracks turning, with dust and exhaust smoke (on/off) |
| March / Kneel / stand | infantry squads | the soldiers march (on/off); kneel down or stand up |
| Deploy | rocket artillery | stabiliser jacks down (Uragan: also the blast shields closed over the cab windows) (on/off) |
| Raise launcher / Traverse | rocket artillery | raises the launcher, turns it to the side (on/off) |
| Traverse | tanks | turns the turret to the side with the gun slightly raised (on/off) |
| Fire | rocket artillery, tanks | rocket artillery: the full battle salvo with its fire, smoke and trails, at a distant target off-screen: deploy, raise, turn, fire, then everything back to travel position; tanks: turn the turret, fire one shot with recoil and muzzle flash, turn back |
| Hit / Death | all | the hit reaction and the destruction (a vehicle leaves its burnt wreck) |
| Reset | all | rebuilds the model in its normal state, e.g. after Death |
| Rotate | all | slowly turns the camera around the unit (on/off) |

While Deploy, Raise launcher, Traverse or Fire is running, the other pose buttons are greyed out. Fire is only available in travel position: for rocket artillery with Deploy, Raise launcher and Traverse all off, for tanks with Traverse off. After Death, only Reset brings the unit back.

| Action (Units page) | Control |
|---|---|
| Rotate around the unit | Left-drag (up and down tilts the view, within limits) |
| Zoom | Mouse wheel |
| Reset the view | Double-click, or Home |
| Close the page | Esc |

## 12a. Sound

The main menu and the loading screens have music; the battle has sound but no music yet.

- **Clicks.** Buttons click when pressed and tick softly when you hover over them; selecting one of your units, giving a move order and giving an attack order each have their own short cue, and an order the game refuses plays a low error sound.
- **Weapons.** Every kind of unit fires with its own sound: tank cannon, infantry fighting (a random few seconds of a firefight recording per squad attack), rocket launchers (one launch sound per rocket of a salvo). Shells and rockets explode where they land; a destroyed unit gets a bigger explosion. A complete miss of a tank or squad makes no impact sound.
- **Engines.** A moving vehicle rumbles for the whole length of its move (tanks with a low track rumble, rocket trucks with a tyre hum); the engine rises in pitch when it sets off and drops when it stops. Infantry moves silently. Sounds are positional: they are louder and pan to the side when the unit is near the camera's view.
- **Forest.** When you zoom the camera in close (roughly the closest third of the zoom range) over a forest, birdsong and the rustle of trees fade in over a second or two, with random bird calls on top; they fade out when you zoom out or pan to open ground.
- **Music.** One track repeats while the main menu is open and plays on over the loading screen of a battle or a campaign; it fades in at the start and fades out over about three seconds once loading is done. Its slider is **Music** on the Settings page (60 % at first).
- **Volume.** Volume, Music, Forest sound and the Sound on/off switch are on the Settings page of the main menu and in the Settings of the battle pause, and are remembered. With the volume at 0 or sound off, nothing is played.

## 12b. Operational map

**Campaign** in the main menu first asks **which side you lead**: NATO and Russia stand one above the other, each with its task, its leading country, the number of its battalions and what is special about it. Click a side (or use the arrow keys) to choose it: the map shows its route and the ribbon its units. **Start as NATO** / **Start as Russia** at the right end of the ribbon begins the campaign; Esc closes the page. The other side is played by the AI. **Continue** skips this choice (a save remembers your side). The staff map of the Suwałki theatre then opens: a living landscape in the evening light, seen at a slant from the air, covering the Baltic coast and the Curonian Lagoon in the north-west, the Kaliningrad oblast, Lithuania, the Suwałki Gap, Poland's Masuria and Podlasie and western Belarus (one hex is 5 km). A loading screen shows while the map is drawn. The formations of the operation stand at their start positions and can be inspected (see **Formations** below); orders: see **Orders** below, turns: see **Turns** below. The **hamburger** (top left, or Esc when nothing is selected) opens the menu with **Save** and **Exit operation**; exiting asks for confirmation and offers to save first when there is unsaved progress.

**Camera.** North is always up (the map does not rotate). The view starts tilted by 52°, and what lies farther away, at the top of the screen, is smaller. **Ctrl** + mouse wheel or holding **Q** / **E** changes the tilt between flat (0°, straight down) and 58°; **V** switches between flat and the last tilt. Drag with the left (or middle) mouse button (the ground stays under the cursor), press W A S D or the arrow keys, or move the cursor to the edge of the window to pan. Keyboard panning is slower the closer you are (about a third of the far-out speed at the closest zoom), so it stays controllable; dragging the ground is not affected. The mouse wheel zooms towards the cursor. Zoomed out fully the theatre fills the width of the window; zoomed in fully you see about 10 hexes across the shorter side of the window. The camera stops at the map border.

**What you see.** Lines keep the same width on screen at every zoom and tilt. The more you zoom in, the more detail fades in: zoomed out you see only the main roads and the large rivers, in the middle range the secondary roads and medium rivers join them, close in also the minor roads and streams. Place names fade in the same way: cities show from far away, towns closer in and large villages only close in; in the distance and next to a more important place small ones have no name; names are written in the local language, so places in Belarus and the Kaliningrad oblast appear in Cyrillic.

| Drawn as | Meaning |
|---|---|
| Strips of green and brown | open ground (plains, fields, hills) |
| Dark patches with tree crowns | forest |
| Street grids with lights | towns and cities; the glow is stronger over the big ones |
| Blue surfaces that mirror the sky | the sea, lagoons and lakes |
| Darker, damp green | marsh and wet meadows |
| Light and dark slopes | relief (heights are exaggerated) |
| Light sand line | main road; thinner and fainter: secondary road (middle and close zoom), minor road (close zoom) |
| Blue-grey lines | large, medium and minor rivers |
| Light dash-dot line | country border |

The west of the map still lies in the evening sun, the east already in dusk; clouds drift over the land. This is only the look: it says nothing about the weather or the time of a battle. The land is not coloured by side: **P** (or **Map options**) lays the colours of the sides over the countries and hatches those that are closed to you. It is off at the start; closed countries always lie a little darker.

The terrain is drawn from real geography, not from the hexes: the coastline, the lagoons and the lakes, forests, fields, marshes and towns are their real shapes (to about 250 m) with soft edges; the streets and houses inside a town are made up, and the relief shading comes from real heights. A lake smaller than a hex (Wigry, Hańcza) shows although its hex counts as land. The hexes underneath only decide movement and borders, so the terrain named for a hex can differ from what is drawn under part of it. Which road is "main" is worked out from how far it runs on the map, not from its real road category yet, so the hierarchy is approximate; roads and rivers still run along the hexes.

**Grid and the hex under the cursor.** The hex grid is hidden; **G** shows or hides a thin, faint helper grid over the map (press it again to hide it). Pointing at a hex outlines it in amber and describes it in one line above the ribbon: the place (or, on a map without place names, the hex's column·row), terrain, elevation in metres, road and river if they cross it, the country and its stance to you, and, on ground that has changed hands, who holds it – for example "Suwałki, 5 km east · Forest, 143 m, road · Poland, own country". Picking follows the raised relief, so the line describes the hex really under the cursor at any tilt.

| Action (operational map) | Control |
|---|---|
| Pan | Left-drag, W A S D, arrow keys, or the cursor at the window edge |
| Zoom | Mouse wheel (towards the cursor) |
| Tilt | Ctrl + mouse wheel, or hold Q (flatter) / E (steeper) |
| Flat / tilted | V |
| Grid on / off | G |
| Place names on / off | N |
| Country borders and names on / off | B (while no battle is pending) |
| Air defence coverage on / off | C |
| Terrain control (occupied ground) on / off | K |
| Objectives on the map on / off | M (also a row in the **Map** window) |
| Country card | T |
| Fight the waiting battle | B, or **Fight this battle** on the battle screen |
| Put the battle screen aside / bring it back | Esc, or **Look at the map** / B, or **Show** |
| Close the battle result screen | Enter or Esc, or **Back to the map** |
| Look at the map after the campaign ends / return to the score | Esc, or **Look at the map** / Enter, or **Show the result** |
| Goals on / off | O, or the **Goals** button; Esc or ✕ closes it |
| Choose a goal (Goals open) | ↑ / ↓, then Enter; or click it |
| Journal on / off | J, or the **Journal** button; the same key, Esc or ✕ closes it |
| End turn | Enter, or the **End turn** button |
| Save the operation | F5, or **Save** in the **Menu** (top left) |
| Strikes tab on / off | S, or the **Strikes** tab of the ribbon; Esc or the **Forces** tab closes it |
| Choose a target / launch | Left click on the target, then **Launch** or Enter; Esc drops the target |
| Politics tab on / off | H, or the **Politics** tab of the ribbon; Esc or the **Forces** tab closes it |
| Choose a decision (Politics open) | 1-7, or click it in the ribbon |
| Choose its country or support package (Politics open) | ← / →, or ‹ › beside the decision |
| Take the decision (Politics open) | Enter, or **Confirm**; Esc drops a second question |
| Levels of the war | Click the level at the right end of the time line |
| Select a formation | Left click on its symbol, or on its slot in the ribbon |
| Next own formation | Tab |
| March the selected formation to a hex | Left click on the hex |
| Attack an enemy formation | Left click on its symbol or hex |
| Ribbon and buttons (staff map) | See **The screen** below: time line, **Map**, **Report**, **Goals** and **Journal** at the top left, the ribbon with your formations and **End turn** at the bottom |
| Order arc (March / Attack / Defend / Cancel order / Info) | Right click on the hex; 1-5 pick an order, Esc closes |
| Cancel the order | Delete, Backspace or X |
| Deselect | Esc, or a click on empty map |
| Exit the operation | Esc (nothing selected) or **Menu** opens the menu: **Save** (F5) and **Exit operation** (asks first; offers to save when the progress is not saved) | |

### The screen

What stands where on the operational map.

- **Time line** (top centre): the date and hours of this turn, the coming turns with a small ring over each day turn, reinforcements on their way and the last turn, the weather that battles start in, and the **level of the war** at its right end (click it for all levels).
- **Buttons** (top left): **Menu** (save, exit), **Map** (what the map shows), **Report**, **Goals** and **Journal**.
- **Ribbon** (bottom): the tabs **Forces**, **Strikes** and **Politics**. Forces shows each of your formations with its drawing, short name and five strength dots; the arrows ‹ › appear when they do not all fit. The chosen one shows its companies, **March**, **Attack** and **Defend**, **Cancel order** when it has an order, how many units are left and when it arrives (or "Click the map to send it"). At the right end: how many formations can still act, and **End turn**. **Strikes** shows your weapons and the number of strikes left (see **Deep strikes**); **Politics** shows your political decisions and the number of decisions left (see **Political decisions**).
- **Symbols on the map**: your formations are rectangles, the enemy's diamonds, on a stem that stands on their place; NATO is always blue and Russia always red. When formations stand close together their stems lean aside, so each one can be clicked. Dots are strength. The short name stands beside your own symbols where there is room; for an enemy, and where there is no room, point at the symbol or select it.
- **Airfields, depots, command posts and air defence** are badges lying on the map: yours round, the enemy's six-sided. Four dots show how much still works (the last one is amber); a destroyed one is grey with a cross, a silenced air defence has an amber stroke and the number of rounds left. Badges close together stand side by side. While you choose a strike target, light corners mark what can be hit, amber corners what can be hit at a cost, and the rest is dimmed.
- **Reach and route**: the light area is where the chosen formation can march this turn. An order is a dashed line with clock times: on the chosen formation's route, when it passes the middle of the first turn, where it stands at the end of each turn and when it arrives; on your other routes only the arrival. A time that would cover a symbol or another time is left out.
- **Attack likely here**: a red dashed line shows which enemy can attack the place where your chosen formation ends this turn, when, and **your odds** (Good, Even or Poor, for example 3 to 2). The odds are an estimate from quick trial battles with what is known now, not a promise.
- **Facts**: press **I**, or right-click an enemy formation, for the full facts of a formation at the top left; the enemy's numbers are not shown. The hex under the cursor is described in one line above the ribbon.
- **Windows** open at the top left under the buttons, one at a time: **Menu**, **Map** (each layer with its key), **Report** (click a line to go to that formation), the **levels of the war** (see **Levels of the war**), **Support from abroad** (see **Outside support**), the report of a strike and the **country card** (**T**, or click a country's name). **Esc**, **✕** or a click on the map closes them. The **Journal** (**J**) and the **Goals** (**O**) open in the same place and close with **Esc** or **✕**; a click on the map leaves them open. Leaving the operation and sending a formation over a border that has consequences ask first, in the middle of the screen.
- **Messages** appear under the time line and go away by themselves; a refusal is amber. When the enemy moves, the edges of the screen take their colour for a moment.
- **Orders**: a right click on a hex with one of your formations chosen shows them in an arc beside it – **1** March, **2** Attack, **3** Defend, **4** Cancel order, **5** Info. One that is not possible is dimmed; point at it to see why.
- **Goals** are amber rings with their points; the mark inside shows who holds them (yours a rectangle, the enemy's a diamond). A dotted line joins the two ends of your main goal, with what to do beside it.

### Countries

Every land hex belongs to one of four countries: Poland, Lithuania, Belarus or Russia (the Kaliningrad oblast). A warm dash-dot line follows the real state border – along the south edge of the oblast, along the Neman, across the Suwałki Gap and along the Belarusian border – and a very faint, large name (POLSKA / LITWA / BIAŁORUŚ / ROSJA, or the English names) lies over each country. Hexes in the sea or in a large lake belong to none. The line about the hex under the cursor, above the ribbon, names its country and that country's stance to you. The line is drawn from the real border (OpenStreetMap), not along the hexes; the hexes only decide which country a hex counts as for the rules. Press **B** to hide or show the borders and the names (on at the start).

### Politics

**Allied contributions.** Two countries lean towards a side and bring troops of their own to it: **Lithuania** leans to NATO and **Belarus** to Russia. A contribution comes once, at the moment the country becomes **belligerent** (goes to war) on the side it leans to; it does not come while the country is neutral or only aligned, and never comes twice. A country that goes to war on the other side brings nothing.

| Country | Joins | Formations | Total strength |
|---|---|---|---|
| Lithuania | NATO | 3 battalions (two mechanised and a tank battalion) | 196 |
| Belarus | Russia | 3 battalions (two motor rifle and a tank battalion) | 176 |

**Where they appear.** The formations stand on the ally's own territory, at their set start hexes, at full strength, with no orders and in the starting posture. If a start hex is taken by another formation or cannot be entered, the formation is placed on the nearest free hex of the same country within 3 hexes. If there is none, that formation is lost: it does not come.

**The join notice.** When allies arrive, a notice appears: "<Country> joins <side> – N formations" (N counts the formations that really appeared), with a **Show** button that moves the camera to them. The new symbols pulse with a ring for a moment, and their names carry the country's code in brackets, so you can tell them apart from the original formations.

**The escalation ladder.** The tension between the blocs is one **shared** level with seven steps, numbered 0 to 6; both sides push it up and it belongs to neither. "Suwałki Gap" starts at level 1, Limited war.

| Level | Name | What may be struck | Notes |
|---|---|---|---|
| 0 | Contained clash | formations | |
| 1 | Limited war | formations, air defence, depots | |
| 2 | Open war | formations, air defence, depots, airfields, command posts | the enemy sanctuary opens |
| 3 | Regional war | the same as Open war | allies join |
| 4 | General war | the same as Open war | no automatic effect |
| 5 | Strategic alert | the same as Open war | no automatic effect; the highest level incidents and decisions can reach |
| 6 | Nuclear attack | nothing | only by Russia's *Use nuclear weapon*; ends the operation |

A strike is refused if its target is an installation on your own soil (enemy units that stand on your soil can be struck), in a country that is closed to you, or of a kind the current level does not allow.

**What raises it.** The rules are in place for: the first breach of an enemy sanctuary (Russian soil for NATO, and the other way round) raising the level by one, once per country and bloc, and a bloc's **first** strike on a town hex in the operation raising it by one (its later town strikes add nothing; the other bloc's first town strike still counts). The game records which bloc caused each rise. Strikes (see **Deep strikes**) are launched from the **Strikes** tab (key S); ground entry is described under **Borders and movement** below, and the level can also be changed from the debug panel.

**What lowers it.** After 3 quiet rounds in a row (a round in which nobody raised the level) it falls back by one step, and the quiet count starts again. The **Stand down** decision (below) lowers it too.

**Allies.** When the level first reaches Regional war, allied countries join automatically: aligned countries go to war on their side, and neutral countries that lean to a side become aligned with it.

**The cap at level 5.** Incidents and ordinary decisions never take the level above 5, Strategic alert. A rise that would go further stops at 5; at level 5 a sanctuary breach still counts as a breach (the country is marked breached) and a town strike still does its damage, but the level does not move. Warnings then read "Already at the highest level – no further escalation". Escalate, Declare hostilities and Invoke alliance are refused at the cap ("Already at the highest level").

**Collapse.** An army **collapses** when it is broken: its present strength is **35 % or less** of all the strength it has fielded in the operation (formations that joined later count from when they arrived; destroyed ones stay in the total), **or** its strength is 55 % or less while the average readiness of its surviving formations is **25 or less**, or it has no formation left. The rule is the same for both sides.

**The end: the nuclear attack.** Level 6 is reached only one way: **only Russia, only at level 5, only while its army is collapsing,** may take the decision *Use nuclear weapon*. This ends the operation at once, any waiting contact battles are dropped, and **nobody wins** – in a nuclear war there are no winners (Russia is judged to have crossed the line). NATO has no such decision. The map fades to grey and then to black, and on the black appear a **mushroom-cloud pictogram**, the headline (**Defeat** if you used the weapon, **Nobody wins** if the enemy did), the lines "Russia used a nuclear weapon. The operation ends." and "Nobody wins.", and a **Main menu** button. There is no score and no way back to the map.

**Borders and movement.** A formation cannot enter a country that is closed to its side: a neutral or hostile country. Such an order is refused. **Russia is closed to NATO until Open war**. The first entry of a formation into the enemy sanctuary raises the escalation level by 1. Attacking out of an aligned country gives the enemy a **casus belli** against that country, shown as a toast. Battles themselves never raise the level.

**On screen.** The right end of the time line shows the name of the current level over a row of small boxes; click it for the **Levels of the war** window (below). Each change of level shows a short notice, such as "Open war – NATO entered enemy sanctuary", or "Calm: level 2 → 1".

**Political decisions.** Instead of waiting for events, you can choose to widen or narrow the war. There are five decisions, the same for both sides, plus Russia's last resort *Use nuclear weapon*. You may take **one decision per turn** (the count resets when your turn starts); a decision is refused while a contact battle is waiting.

**The Politics tab.** Press **H** or click the **Politics** tab of the ribbon. The decisions stand side by side in the ribbon, each with its price under its name (**Level +1**, **Level -1**, **No cost**, **Free answer**): **Escalate** (1), **Stand down** (2), **Declare hostilities** (3), the alliance decision (4), **Demand neutrality** (5), for Russia **Use nuclear weapon** (6), and **Request support** (7, see **Outside support**). A decision you cannot take now is pale but can still be chosen. No decision is chosen when the tab opens.

- **Choose** a decision with its number key or a click. Beside it you read what it does in one line and see **Confirm**, or, in its place, the reason why you cannot take it.
- **Choose the country** with **‹ ›** beside the decision or the **← / →** keys. Its name and stance to you (ally, hostile, neutral) stand between the arrows, and that country is written in white on the map.
- **Take** it with **Confirm** or **Enter**. It is taken at once, except a decision that brings the war to level 5, the highest, and the nuclear attack: these ask a second time, with **Confirm** and **Cancel**, and their Confirm button is red. A message under the time line tells what happened.
- The number of decisions left stands beside **End turn**; point at it to read the rules.

While the tab is open the map darkens and every country in view carries its name and its state: its stance to you and whether it is open or closed to you, how many of your brigades and the enemy's stand in it, and how many brigades would come if it joins.

**Closing.** **H**, **Esc** (the first press only drops a second question), the **Forces** tab or another tab close Politics; it also closes when you select a formation and when your turn ends.

**Use nuclear weapon (Russia only).** NATO never sees this decision. It cannot be taken below level 5 ("Only at the highest level of escalation") or while Russia's army is not collapsing ("Only while the army is collapsing"). When it can be, its **Confirm** is red and it asks twice (the second button reads **Use nuclear weapon**): "Use a nuclear weapon? This ends the operation. Russia is judged to have crossed the line." It uses the turn's decision and is not blocked by standing down.

| Decision | Effect | Escalation cost | Not available when |
|---|---|---|---|
| Escalate | Raises the shared level, which authorises wider strikes | +1 | standing down; already at level 5 (the cap), for both sides |
| Stand down | Lowers the level by 1 and starts a cooldown | -1 | level is already the lowest; you raised the level this turn or last turn; your troops stand in a country you breached or declared hostilities on |
| Declare hostilities (pick a country) | A neutral or aligned country that is not yours goes to war against you (you may now enter it) | +1, free if you already hold a casus belli against it | standing down; the country is yours or already at war with you; the level would go above 5 |
| Invoke alliance (pick a country) | An aligned country of your bloc goes to war on your side | +1 | not your ally, or already at war; standing down; the level would go above 5 |
| Demand neutrality (pick a country) | An ultimatum: a country aligned with the enemy becomes neutral, closed to both sides | none | the country is not hostile to you; it refuses ultimatums; the level is above 2 (Open war or higher); enemy troops stand on its soil |
| Use nuclear weapon (Russia only) | Level 5 → 6: the operation ends, nobody wins | +1 | not Russia; the level is below 5; Russia's army is not collapsing |

**Invoke alliance** is named per side: NATO calls it **Invoke collective defence**, Russia **Invoke the Union State**. Declaring hostilities on a neutral country makes it join the other side. **Lithuania refuses ultimatums**: it is a NATO member with allied troops on its soil, so Demand neutrality on it is always greyed out (the other countries accept).

**Stand down and the cooldown.** After you stand down, you cannot take the escalating decisions (Escalate, Declare hostilities, Invoke alliance) for **2 turns**; the reason beside such a decision says how many are left. Stand down and Demand neutrality stay available. Calm decay does not raise the level again.

**Levels of the war.** Click the level at the right end of the time line (click again, **Esc** or **✕** to close). The window has one line per level, 0 to 6, with the current one marked **Now**; point at a line to see what may be struck there and what happens on reaching it. Below, for each side: **Levels raised** and **taken back** during the whole operation, and, for your own side only, your **army strength** and **readiness** with the values at which the army collapses (amber while it is collapsing).

**What happened.** Changes of stance and level, decisions, sanctuary entries and arriving reinforcements are kept in the **Journal** (**J**, filter **Politics**). The journal and the countries on the map show effects only and never say who decided; only the Levels window shows what each side did to the level.

**Outside support.** Beyond the countries on the map, each bloc has **supporters** off the map: NATO has the **NATO allies**; Russia has **North Korea**, **China** and **Iran**. A supporter can send a **package** of formations or weapons to its side. To ask for one, choose **Request support** (7) in the **Politics** tab. The window **Support from abroad** opens at the left; click a package there, or go through them with **‹ ›** or **← / →**, then press **Confirm** (or **Enter**).

- **Supporters.** The window lists the supporters of your side with a status: **Supporting** (a package of theirs has been taken), **Considering** (they would send help, but no package is available yet) or **Uninvolved**.
- **Packages.** The chosen package shows what arrives, the **entry country** it comes through, the **delay** in turns, the **level band** in which it can be requested, its conditions and, if you cannot request it, why. Its escalation cost stands under **Request support** in the ribbon. Requesting a package uses the turn's decision. It arrives after its delay and cannot be requested twice.
- **Free answers.** A request raises tension for the other bloc too: when one side takes a package, a package of the other bloc that answers it can be taken **free of charge** ("Free answer"). The window shows what the other bloc has requested. In "Suwałki Gap" the NATO allies and North Korea answer each other.
- **Level.** A paid request raises the shared level by its cost; if that lifts it to level 3 (Regional war), allies join as described under **Allies** above. Free answers do not move the level.
- **Arrivals on the map.** Until a package arrives, a **dashed symbol** stands at its entry hex with "+N" in it (N formations) and "in n turns" beside it. When it arrives the formations appear at full strength and a toast announces it.

| Package | Side | Level band | Cost | Delay | Arrives |
|---|---|---|---|---|---|
| Allied reinforcements (US armour and a NATO mechanised battalion; strength 130 in all) | NATO | 1-3 | 1 | 4 turns | western Poland (Olsztyn area) |
| North Korean expeditionary force (two infantry battalions; strength 124 in all) | Russia | 2-3 | 1 | 4 turns | through Belarus |

**Strike means packages.** Some packages bring long-range **strike means** (missiles and drones) instead of formations. What you hold is listed at the bottom of the support window (**Your weapons:**). Arrival is announced by a toast.

| Package | Side | Level band | Delay | Strike means |
|---|---|---|---|---|
| Chinese missile components | Russia | 1-2 | 6 turns | +4 Kh-101 |
| Iranian drones | Russia | 1-3 | 2 turns | +8 Geran-2 |
| Allied cruise missiles | NATO | 2-3 | 2 turns | +4 Storm Shadow, +2 Tomahawk |

- **China is conditional.** It can be requested only while Russia has caused at most 1 net escalation step. If the conditions lapse before delivery, the package is **withdrawn**; the support window then shows the reason.
- **Allied answer.** The **Allied cruise missiles** can be taken **free** as the answer to the Chinese or Iranian package.

**North Korean troops and Belarus.** The North Korean force enters through Belarus. While Belarus is closed to Russia, the dashed symbol reads "waiting – Belarus closed" and the troops do not arrive until it opens. If Belarus is only **aligned** (not at war) when they arrive, NATO gets a **casus belli** against it, shown as a toast.

### Deep strikes

As leader you can hit the enemy far behind the front with missiles and drones. A strike is not a battle: it is resolved at once, damages an installation or a formation, and always raises the tension. You launch strikes from the **Strikes** tab of the ribbon on the operational map (see **Making a strike** below).

**Weapons.** Strikes use real, named weapons. **A weapon belongs to one side**: NATO and Russia each have their own list, and a side can never fire or be given the other side's weapons. **Stock is per side**: each side keeps its own count of each of its weapons. A strike spends the missiles it launches whether or not they hit. One hex is about 5 km; a range above 120 hexes means "anywhere on the operation map".

NATO:

| Weapon | Type | Range | Largest salvo | Accuracy | Interception | Damage (installation / formation, per hit) | Start stock |
|---|---|---|---|---|---|---|---|
| JASSM-ER | air-launched cruise missile | 925 km (185 hexes, whole map) | 12 | very high (90%) | fairly easy (70% of the normal chance) | 40 / 2 | 24 |
| ATACMS | ballistic missile | 300 km (60 hexes) | 4 | good (80%) | hard (45%) | 35 / 3 | 12 |
| PrSM | ballistic missile | 500 km (100 hexes) | 3 | very high (85%) | hard (40%) | 40 / 3 | 8 |
| Homar-K | rocket artillery | 290 km (58 hexes) | 24 | moderate (70%) | almost normal (90%) | 20 / 2 | 36 |
| Warmate | loitering munition (drone) | 50 km (10 hexes) | 20 | low (60%) | easy (130%) | 8 / 1 | 40 |
| Storm Shadow | cruise missile | 550 km (110 hexes) | 9 | very high (85%) | fairly easy (85%) | 40 / 2 | 0, arrives only from allies |
| Tomahawk | ship-launched cruise missile | 1 600 km (whole map) | 9 | very high (85%) | almost normal (90%) | 40 / 2 | 0, arrives only from allies |

Russia:

| Weapon | Type | Range | Largest salvo | Accuracy | Interception | Damage (installation / formation, per hit) | Start stock |
|---|---|---|---|---|---|---|---|
| Iskander-M | ballistic missile | 500 km (100 hexes) | 3 | good (80%) | hard (40%) | 45 / 3 | 18 |
| Kinzhal | air-launched ballistic missile | 2 000 km (whole map) | 2 | good (75%) | very hard (25%) | 45 / 3 | 6 |
| Kalibr | ship-launched cruise missile | 1 500 km (whole map) | 12 | good (80%) | normal (100%) | 35 / 2 | 20 |
| Kh-101 | air-launched cruise missile | 2 500 km (whole map) | 12 | very high (85%) | fairly easy (80%) | 40 / 2 | 20 |
| Geran-2 | long-range strike drone | 1 800 km (whole map) | 24 | low (55%) | very easy (150%) | 12 / 1 | 40 |

Accuracy is the chance that a missile that was not intercepted hits. "Interception" is how much of the air defence's normal chance applies to the weapon: ballistic missiles are hard to stop, cruise missiles and rockets are closer to normal, drones are easy to stop. "Start stock" is what a side holds when "Suwałki Gap" begins; **arrives only from allies** means the side starts with none and gets that weapon only through outside support (a support package can add it to the stock). The launching platform (ship, aircraft, truck, drone site) does not change the rules, but the map shows it (see **Launch markers** below).

**Launch markers.** Each launch on the staff map shows what fired it at the launch point: a fighter, a bomber, a ship, a truck launcher or a drone site (a submarine silhouette exists but no weapon uses it yet). Next to the marker a label names the platform, for example "fighter-launched (F-16 Block 52+)"; it is readable when you zoom in. A ring at the launch point pulses once as the weapon fires. A launcher, ship or drone site appears about a second before the first missile leaves, stays while the missiles are in flight and then fades out in under a second. An aircraft flies in from behind the launch point facing the target, fires as it passes the ring, then banks away in a U-turn and fades. You see markers only for launches you can see; launches hidden by fog leave none. Several launches from the same hex stack next to each other instead of overlapping.

The launch point is the nearest own site within the weapon's range of the target: an airfield for fighters and bombers, any of your own battalions for truck launchers (every battalion carries a rocket-artillery company), a sea hex next to your coast for ships (a ship is always shown at sea). If there is no such site, the weapon fires from a standoff point at about its range from your home border. Drones always use the standoff point.

**Stock and resupply.** At the end of each full round (after both blocs have moved) each side receives more of some weapons: NATO 4 JASSM-ER, 6 Homar-K and 6 Warmate; Russia 3 Kh-101 and 8 Geran-2. The other weapons are not resupplied, so use them with care. There is no upper limit.

**Strikes per turn.** Each bloc may make 2 strikes per turn (one strike is one salvo of 1 to the largest salvo at one target). Strikes are separate from the political decisions of the turn. The count is restored when the bloc's turn begins.

**Targets.** You can strike enemy installations that are not yet destroyed, and enemy formations. Installation kinds are airfields, depots, command posts (C2) and air defence; the escalation level decides which kinds may be hit (see the ladder above: formations from level 1, air defence and depots from level 2, airfields and command posts from level 3). A strike is refused with a reason when:
- the target is unknown, already destroyed, or on your own soil;
- the country is **closed**: enemy soil (for example Kaliningrad or Belarus for NATO) stays closed until the level reaches Open war; a country allied with the enemy is likewise closed;
- the level does not yet allow that kind of target;
- the target is **out of range**: the range is counted from the nearest hex of your own country or of a country aligned with you or at war on your side (a country that joins you counts from then on);
- you have too few missiles of that means, a salvo of 0 or above the largest, or no strikes left this turn.

A refused strike costs nothing.

**Interception.** Air defence sites of the target's owner whose reach covers the target hex try to shoot missiles down. There are three types of site:

| Type | Examples | Reach | Cruise | Ballistic | Air-launched ballistic (Kinzhal) | Rocket | Drone | Loitering |
|---|---|---|---|---|---|---|---|---|
| Short-range | Pilica+, Pantsir-S1 | 4 hexes (20 km) | 50% | 0% | 0% | 40% | 60% | 60% |
| Medium-range | NASAMS / Narew, Buk-M3, Tor | 10 hexes (50 km) | 60% | 20% | 10% | 50% | 60% | 50% |
| Long-range | Patriot / Wisła, S-400 | 30 hexes (150 km) | 55% | 50% | 30% | 50% | 40% | 30% |

Short-range sites are good against drones and low-flying cruise missiles but cannot touch ballistic missiles; long-range sites cover a wide area and are the only real answer to ballistic missiles. The figures are first estimates and will be tuned.

Each site's chance is the figure above scaled by its **integrity**, so a damaged site defends worse (a site at 50% integrity has half the chance). **All covering sites act together as one interception roll** per missile: the chances combine (two sites of 50% give 75%), the result is capped at **90%**, and then it is multiplied by the weapon's interception figure from the weapon table (JASSM-ER 70%, Iskander-M 40%, Geran-2 150%, and so on). Every missile is rolled separately: first interception, then, if it got through, the hit. Battles and aircraft are not affected by air defence yet.

**Suppression.** A strike that hits an air defence site without destroying it **silences it for the rest of that round and the whole next round**; a silenced site does not take part in interception at all. It still repairs, can still be hit, and a destroyed site never returns. So striking the air defence first is how you prepare a strike on what it protects.

**Escalation.** Every accepted strike is an incident on the ladder. The first strike into a country that is the enemy's sanctuary raises the level by one (once per country and bloc); a bloc's first strike on a town hex in the operation raises it by one, later ones add nothing. This happens **even if all the missiles were intercepted or missed**. A strike never takes the level above 5 and never ends the operation; at level 5 the words beside the target read "Already at the highest level – no further escalation".

**Damage is lasting.** An installation has integrity from 100 to 0. Each hit takes off the means' damage; at 0 it is **destroyed** and stays so. A damaged but not destroyed installation recovers 5 points at the end of each full round (up to 100). A formation hit loses strength from its strongest company; when all its companies reach 0 the formation is destroyed and removed from the map. What a damaged installation does to battles (fire support, ammunition, command points) is not in the game yet.

**Installations in "Suwałki Gap".** Each side has 8: 2 airfields, 2 depots, a command post and 3 air defence sites. NATO: airfields near Olsztyn and Białystok, depots at Ełk and Kaunas (Lithuania), a command post at Białystok; air defence: long-range at Białystok, short-range at Suwałki, medium-range near Olsztyn (next to the Olsztyn-Mazury airfield). Russia: airfields at Chernyakhovsk and Lida (Belarus), depots at Kaliningrad and Grodno (Belarus), a command post at Kaliningrad; air defence: long-range at Kaliningrad, medium-range at Grodno, short-range at Chernyakhovsk (by the airfield). In practice, at the first level NATO can reach only Russian formations standing in Poland; Kaliningrad targets open at Open war and Belarusian ones at Regional war.

**Installation markers.** The staff map shows every installation of both sides (there is no fog yet) as a small badge in the bloc's colour – yours round, the enemy's six-sided – with a sign for its kind (airfield, depot, command post, air defence) and **four dots** beneath for how much still works. A destroyed installation is a grey badge with a cross and no dots. Badges update when an installation is hit or repaired. Point at one for a card with its name, country, **Works** ("3 of 4", or "Destroyed") and what it gives: an airfield – fire support in nearby battles, and similarly for the other kinds.

**Making a strike.** Press **S** or click the **Strikes** tab of the ribbon. It opens only on your turn, with no battle waiting and the operation not over; otherwise a message says why.

- **Choose a weapon.** The ribbon shows **only your own side's weapons**, each as a side drawing with its name and the number you have left, all drawn to one scale (small drones are enlarged). Weapons you still have stand first, longest range first. The tab opens with the first one already chosen. Beside the chosen weapon you read its **Range** and **Accuracy**; point at it for its designation and type, the launching platform, how easy it is to shoot down, the largest salvo and its real size. A weapon you have none of is pale; you can still choose it, and it says so: "None left." with how many more come each turn, that only allies can send more, or that no more will come. When you have made all your strikes, it reads "No strikes left this turn".
- **Salvo.** **−** and **+** beside the weapon set how many are fired at once ("Fire 3 at once"), from 1 to the largest salvo, never more than you have. The strikes left this turn stand beside **End turn**.
- **Targets.** While the tab is open the map darkens a little and the enemy's possible targets are marked. Corners in your side's colour mean the target can be struck. **Amber** corners mean it can be struck if you first raise the level of the war. A dimmed symbol cannot be struck. While a weapon is chosen the map also shows the air defence cover.
- **Aim.** Point at a target and words appear beside it: in large letters the chance that **at least one** missile hits, then the rows described under **Strike forecast**; or, if it cannot be struck, why ("Out of range", "Needs level: Open war", "Closed country" and so on). The planned flight is drawn from the launch point, with the weapon's range circle unless the circle is wider than the screen. The cursor becomes a crosshair over a target you can strike.
- **Launch.** Click the target to fix it; **Launch** and **Cancel** appear under the words. Press **Launch** or **Enter**. If the target is amber the button reads **Raise the level and launch**: the Escalate decision is taken first, which uses this turn's decision, and then the strike is made. Click another target to aim there instead; **Cancel**, **Esc** or a click beside any target drops it and costs nothing. A click on a target that cannot be struck shows the reason as a message.
- **Closing.** **S**, **Esc** (the first press only drops a fixed target), the **Forces** tab or another tab close Strikes. It also closes once a strike has been made (press **S** for the next one). If the level was raised but the strike then failed, a message says so and why.

**Strike report.** Shortly after the last impact on the map a window **Your strike** opens at the left. It shows the weapon and how many were fired, the target and its country, how many **hit**, were **shot down** or **missed**, the target's **condition** (installation) or **strength** (formation) before → after (or "No damage", and **Destroyed**), whether an air defence site was silenced, who shot missiles down, the **level of the war** and what raised it, **weapons left** and **strikes left**.

- After 9 s the window shrinks to one line; pointing at it pauses the timer. **Enter**, a click or **Show in the journal** opens the Journal at this strike. **Esc** shrinks it, **← / →** or **‹ ›** go through the other reports, and **✕** removes it.
- **Enemy strikes** made during the other bloc's turn are shown one after another, 3.5 s each, as **Enemy strike**; their weapons and strikes left are not shown. All reports are cleared when your next turn begins.

**On the map.**

- **Arcs and impacts.** Each missile flies its own arc: a hit ends at the target, an intercepted missile bursts in mid-air at an air-defence site, and a miss lands beside the target. The impact looks different for an installation, a formation and a town hex. The traces stay on the map until your next turn begins, and at most 8 are kept (a whole salvo counts as one; the oldest drop first), and they keep the weapon's arc.
- **Reading a trace.** Every missile of a salvo is drawn separately (at most 6 are drawn; a "+n" at the target counts the rest), launched a fraction of a second after the previous one, in your side's colour with a head in the weapon's glyph. The shape tells the weapon apart at a glance: a **ballistic** missile (ATACMS, PrSM, Iskander-M, Kinzhal) climbs in a **high arc** and arrives very fast, Kinzhal the fastest with a lower arc; a **cruise** missile (JASSM-ER, Storm Shadow, Tomahawk, Kalibr, Kh-101) flies **low and flat** on a thin long line; a **drone** (Geran-2, Warmate) crawls slowly on a low **wobbling dotted** line; a **rocket** (Homar-K) makes a **short, thick** medium arc. On a short strike every flight takes about the same minimum time, so compare the weapons on long shots.
- **How a missile ends.** A trace that **stops short** of the target (about 70% of the way, with the interception mark) was **intercepted**. A small **puff of dust beside the target** is a **miss**. A hit ends in a burst: a **blast** for cruise missiles, a **heavy blast** with a second shockwave for ballistic ones, a small flash without smoke for drones, and a scatter of **cluster bomblets** for Homar-K rockets.

**Strike forecast.** The words beside a target give, under the large percentage: **Target**, **Weapon**, **Shot down** (the chance for each missile, or "Air defence is silent" / "No air defence"), **Salvo** (how many of those you have), **Likely hits** (salvos of 2 or more), the expected **Condition** of an installation or **Strength** lost by a formation, **Destroyed** (when there is a chance), and **Price** (levels of the war it raises, or "No cost"), with amber lines saying why it raises them. These are **averages, not guarantees**: a single strike can do much better or worse. No forecast is shown for targets you cannot strike.

### Air defence on the map

Press **C**, or use the **Air defence cover** row in the map options, to show where air defence reaches. It is off at the start. While the **Strikes** tab is open with a weapon chosen the overlay shows by itself, and when the tab closes the map returns to the state it had before.
- **Zones.** Each air defence site draws its reach as a **solid zone in its owner's colour**. A **suppressed** site's zone is drawn **dashed, grey and hatched**.
- **Marker.** A suppressed site's marker turns **grey with an amber slash** and shows the **number of rounds left** until it fires again.
- **Card.** Pointing at a site shows its type with examples, its reach, and for a suppressed one "Suppressed – n rounds left".
- **At a target.** The words beside a target say how likely each missile is to be **shot down** there, or that air defence is silent or absent.
- **Report.** When a strike silences a site, the strike report adds "Suppressed for n rounds".

### Turns

The operation is played in turns of 12 hours. Each turn both blocs move, one after the other: the bloc you chose always moves first, then the other, and then the next turn begins. Odd turns are day (06:00–18:00), even turns night (18:00–06:00). The **time line** at the top centre shows the date and hours of the turn and the turns to come. It also names the **weather**: a day turn brings rain that has just passed (Rain), a clear day (Clear) or haze (Haze), a night turn dusk (Dusk) or a storm at sunset (Storm clouds). Every battle that starts from the orders of that turn is fought in it; it has no effect on the rules, and a loaded campaign keeps it. **End turn** (at the right end of the ribbon, or **Enter**) carries out your orders (see **End of turn**) and hands the move to the other bloc. Who moves is shown by words in that bloc's colour under the time line, such as "Russia moves"; when the other side moves, the edges of the screen take its colour for a moment as well. The button is greyed out, with a tooltip, while a contact battle is waiting to be fought.

NATO is always blue and Russia always red, whoever is viewing. Your own formations are rectangles and the enemy's diamonds. You command the bloc you chose and the computer plays the other (see **The opponent's leader**); with `--hotseat` both are yours and the view follows the bloc to move. `--side=nato` or `--side=russia` picks your bloc.

### Formations

The operation "Suwałki Gap" places 13 battalions on the map: six Polish (NATO, four mechanised and two tank, strength 392 in all) in north-eastern Poland facing the Kaliningrad oblast, the Gap and Belarus, and seven Russian (five motor rifle and two tank, strength 410 in all), split between the Kaliningrad oblast and Belarus around Grodno. There are no separate artillery formations: the rocket artillery is part of every battalion. You view the map as NATO; starting the game with `--side=russia` shows it from the Russian side instead.

**Symbols.** Each formation is a symbol of fixed size on screen (it does not grow or shrink with the zoom), on a stem that stands on its hex:

| Part of the symbol | Meaning |
|---|---|
| Rectangle | your formation |
| Diamond | enemy formation |
| Blue / red | NATO / Russia (never swapped) |
| Cross with an oval inside | mechanised infantry (or motor rifle) battalion |
| Oval | tank battalion |
| Five dots below | strength: lit dots ≈ fifths of full strength (rounded; one stays lit while anything is left) |
| Short name beside it, e.g. "Mech 2/15" | battalion and its brigade or higher formation (2nd battalion of the 15th Mechanised Brigade). Your own show it where there is room; any symbol shows it while pointed at or selected |
| Filled with light (or solid red for Russia) | the selected formation |
| Pale | your formation has moved this turn |
| Dashed amber ring on the ground | the formation is in contact |
| Small sign above it | your formation's posture (seen from the middle zoom level inward): a double chevron for March, a spear for Attack, an arc over a bar for Defend |

Pointing at a symbol brightens it. Symbols do not stack: where formations stand close together, their stems lean aside so that each can be seen and clicked.

**The four formation types.**

| Type | Side | Companies | Strength |
|---|---|---|---|
| Mechanised Battalion | NATO | 4 × Mechanised Infantry Squad, 2 × M1A2 SEPv3 Abrams, 1 × Homar-K | 66 |
| Tank Battalion | NATO | 4 × M1A2 SEPv3 Abrams, 1 × Mechanised Infantry Squad, 1 × K9 Thunder, 1 × Homar-K | 64 |
| Motor Rifle Battalion | Russia | 2 × Motor Rifle Squad, 4 × T-72B3, 1 × 9K57 Uragan | 58 |
| Tank Battalion | Russia | 4 × T-72B3, 2 × Motor Rifle Squad, 1 × 2S19 Msta-S | 60 |

Strength is the sum of the companies' hit points – the same units that fight when a battle starts. Every battalion has seven companies and **brings one artillery company** of its own: rocket artillery (Homar-K or Uragan), except the Russian tank battalion, whose artillery company is a 2S19 Msta-S howitzer (the Polish tank battalion has a K9 Thunder howitzer besides its Homar-K); there are no standalone artillery formations on the staff map, so a contact battle is **7 against 7**. Artillery is meant to fire from **behind the front**, and the enemy AI uses it that way: its rocket company stays back and shells your units in range instead of rushing forward. A defending AI also **holds around its objective** rather than marching out to meet you.

**The ribbon.** Choosing one of your formations (click its symbol or its slot in the ribbon, or press **Tab** for the next one; the camera moves to it if it is off screen) opens it in the ribbon: how many of its units are left ("30 of 40 units"), **March**, **Attack** and **Defend**, **Cancel order** while it has an order, and when it gets there ("Arrives 18:00", or "Stops 18:00" when a contact halts it short), or "Click the map to send it".

**Facts.** The full facts of a formation are written at the top left: its name, the brigade or corps above it (for a joined ally also its country), and the nearest place. For your own formation also units left, **readiness** in per cent, posture and each unit type with its numbers ("Abrams, 3 of 4"); for an enemy only the unit types, no numbers. Open them with **I** (for the selected formation, or the symbol under the cursor), with **Info** (5) in the order arc, or by right-clicking an enemy symbol. They do not follow the selection: they stay on the same formation until you close them with **I**, **Esc** or a click on the bare map. They give way while a window is open at the left.

| Action | Control |
|---|---|
| Arm a posture for the next map click | **1** March, **2** Attack, **3** Defend (with one of your formations selected). The next left click on a hex gives that order; while the formation has no order, the armed posture is the lit button in the ribbon, and the route preview uses it. **Esc** or the same key again cancels the pick |
| Open the order arc on your own symbol | Right click it. It offers **Info** (key **5** or **I**), which shows the facts, and **Cancel order** while the formation has an order |
| Order an attack from the arc / see an enemy | With your formation selected, right click the enemy symbol: the order arc opens on its hex (**2** Attack; **5** Info shows that enemy's facts). With nothing selected the right click shows its facts directly |
| Open the order arc on a bare hex | Right click the hex; it also has **Info** |
| Close the facts | **I**, **Esc**, or a click on the bare map |

### Front line

A thick light line with small teeth runs between the two blocs. It is a **display, not a rule**: every land hex within 3 hexes of a formation counts as held by the side of the *nearest* formation (a tie, water and hexes out of reach are held by nobody), and the line follows the border between the two zones. The teeth point towards the enemy as seen by the side you view the map from, so they swap sides when the viewer changes. The line is smoothed; with the grid shown (**G**) at the closest zoom it follows the exact hex edges. It is redrawn after every move and while the formations slide it is hidden. Press **K** to show or hide the occupied ground (ground held by a side other than its country's). There is no line while the blocs are further than 6 hexes apart.

### Orders

With one of your formations selected, point at a hex to see how it would get there, and left click to order it there. A formation has at most one order; a new order replaces the old one. Orders are carried out when you end your turn (see **End of turn**).

**Giving an order.** With one of your formations selected (on your turn), **left click** a hex to send it there: the default order is **March**, whatever the formation did before. Giving an order is a two-click gesture:

1. **Click your symbol** (or its slot in the ribbon) to select it (it is now "armed"). Clicking the selected symbol again deselects it.
2. **Move the cursor** over the map: a live line runs from the formation to the hex under the cursor, with the arrival times written on it and, when there is something to say, a note at the target. How many formations can still act stands at the right end of the ribbon ("3 of 6 can act"). If the target is not allowed (water, a closed country, ...) a red cross and the reason appear there; with no orders left the note says so, and a click does nothing.
3. **Click the hex** to issue the order; the line settles into the slightly faded line of an issued order.

While a formation is armed (and while you aim) a thin **reach contour** surrounds the hexes it can get to in **one march turn**: it stretches along roads, stays short in forest and marsh, stops at water, and does not run through the zone next to an enemy (you can end a turn on a hex next to him, not pass it). It is always the march reach, also when you pick Attack or Defend with keys 2-3. It disappears with **Esc**, after the order is issued, or when you deselect the formation.

The sign above each of your symbols shows its **posture**. With a formation selected, the ribbon has the buttons **March**, **Attack** and **Defend**, the current one lit: click one to change the posture. With an order issued the order is kept and the route is re-planned; without one, the posture is picked for your next click on the map. Hover a button for what it does. The buttons are dimmed on the enemy's turn, while formations are sliding and while a full screen or a question is up. Keys **1-3** (March, Attack, Defend) pick the posture for your next click on the map while the formation is selected or while you aim, and the line follows. **Esc** steps back one level at a time: a chosen posture, then a pending confirmation (see the preview section below), then aiming, then the selection. Panning with the left mouse button on empty ground, the wheel, WASD and the screen edges all work while you aim. Dragging the cursor instead of clicking twice is not supported.

**Right click** a hex to open the **order arc** beside it (it works also while you aim and does not deselect); it follows the hex when you pan, zoom or tilt, and stays on screen. Each order is a numbered circle with its name:

| Order | What it does |
|---|---|
| 1 March | go there, around enemy zones of control |
| 2 Attack | go there and attack, entering enemy zones and stopping in contact |
| 3 Defend | go there in the defensive posture, around enemy zones |
| 4 Cancel order | drop the formation's order; dimmed ("Cancel order, none given") when it has none |
| 5 Info | show the formation's facts (key **5** or **I**) |

Point at an order and the route preview on the map switches to that posture. Click it or press its number; **Esc**, a click elsewhere or another right click closes the arc. On an enemy-held hex March and Defend are not possible. An order that is not possible is dimmed; point at it and the reason appears after its name. A refused order also says why in a short message:

- a contact battle has to be fought first;
- not your formation;
- cannot go there (for example a lake);
- hex occupied (another of your formations stands on the target);
- only the Attack posture can target an enemy formation (March and Defend refuse it);
- no route in this posture (for example, the way is blocked by enemy zones of control while marching);
- already in this posture (when you pick the posture it already has);
- the country is closed to you (neutral or hostile; see **Borders and movement** under Politics).

**Attacking.** Select your formation and **left click** the enemy symbol (or its hex), or right click the enemy hex and choose 2 Attack. The formation marches towards it, never enters the enemy hex, stops next to it ("contact") and the battle starts at the end of your turn. If it is already next to the enemy, it does not move and fights at the end of the turn. The order stays after the battle, so an undecided fight is repeated next turn. If the enemy has moved away by then, the formation simply goes to the hex it left; if one of your own formations stands there, the order is dropped.

**Postures.** The posture comes with the order: choose it in the order arc, with the ribbon's buttons or with keys 1-3. It decides how many points the formation can spend in one turn (for a formation with 8 move points):

| Key | Posture | Points | Enemy zone of control |
|---|---|---|---|
| 1 | March | 8 (100 %) | the route goes around it |
| 2 | Attack | 6 (75 %) | the route may enter it, but the formation stops there ("contact") |
| 3 | Defend | 4 (50 %) | the route goes around it |

Giving a new order replaces the old one.

**Re-aiming from the head.** Click the end of an issued order's line (its head, within about 14 pixels) and then another hex: the order moves. The old line stays dim while you aim, and a note at the target says "Free" for an order given this turn or "Costs 1 order" for an older one. Esc keeps the old order; clicking an own symbol near the head selects the formation instead. Cancelling stays on Delete, the ribbon and the order arc.

**Cancelling.** With the formation selected, press **Cancel order** in the ribbon, choose 4 in the order arc, or press **Delete**, **Backspace** or **X**. The line disappears; if the formation had no order, the message "No order to cancel." appears.

**Reading the orders.** Every order is a dashed line in your side's colour. The mark at its end tells its kind: a ring for March, a defence arc for Defend, a spear head and four red brackets round the enemy symbol for an attack on an enemy. **Clock times** on the line say when the formation will be there ("18:00", with the date when it is more than a day ahead): on the route of the selected formation the middle of the first turn, the end of each turn and the arrival; on the others only the arrival. Orders you have issued are drawn slightly faded so they differ from the preview; the enemy's orders are never shown. While you aim, the dashes flow along the line, and a thin faint second line shows the route of the other posture (March or Attack) when it differs. If another of your formations already has an order to the same hex, an amber warning triangle appears there with the note "… goes here too. The second to arrive is halted." When zoomed far out, a short order is still drawn as a short stub with an arrowhead, so it stays visible.

**Step costs.** Road 1, open ground and towns 2, forest and hills 3, marsh 4. Crossing a river without a bridge costs +2 more. Lakes cannot be crossed. Only one formation can stand in a hex, but you can pass through your own formations. The zone of control is the ring of hexes next to an enemy formation. Unused points are lost at the end of the turn, and a formation can always move at least one hex per turn, even if that costs more than its points.

**Reading the preview.** Before you click, a dashed line runs along the route with the arrival times on it. A note at the target appears when there is something to say: "Stops at the enemy", "No orders left this turn.", or the price of re-aiming. If there is no way, a red cross with the reason appears: water, an enemy formation on the target hex, a hex already occupied, or no route. A hex in a country closed to you is outlined in red with a cross and a note such as "Russia: closed" and why. At the first hex of each incident the route shows a sign with a few words: an amber bar across the route where it enters the enemy sanctuary, an amber triangle marked "CB" for an attack out of an aligned country (issued orders keep the signs without the words). An order with an incident needs confirmation: **Enter** confirms, **Esc** cancels.

### End of turn

When you press **End turn**, your orders are carried out one formation at a time, in the order of battle. Each formation spends its points for the turn on its route and slides along it. **Space** or a click skips the slide.

An order stays on the formation: it keeps following it on later turns until one of these happens.

- **Arrived** – the formation reaches the destination and the order is done.
- **Contact** – a formation in the Attack posture comes next to an enemy and halts. It keeps its order.
- **Dropped** – the order is cancelled and reported when the destination has been taken, no route is left, or the way is blocked by your own formations. If a country on the way has become closed, the report says "Order dropped: country closed".
- **Halted** – a formation that would attack into a country it may not attack into stops, and the report says "Halted – cannot attack into <country>".

**Turn report.** After the turn, press **R** to open (or close) the turn report: one row per order carried out, with what happened to it. Click a row to centre the map on that formation.

**Goals.** Press **O** (or the **Goals** button at the top left) to see what your side is scored on. The window opens at the left and shows **only your own side's goals and the neutral ones** – you never see what the opponent plays for.

- **At the top:** your main goal as the title (NATO "Keep Suwałki connected with Kaunas", Russia "Connect Kaliningrad with Belarus"), the turn out of 30 with the lead needed to win (5 points), and the points you would have **if the war ended today** out of all you can have.
- **One row per goal,** the main one first, with its points in the holder's colour (grey when nobody holds it); a **+** marks points you would get now.
- **Main goal.** It is a connection, not a fixed road: **any route** of land hexes counts. NATO's road to Kaunas is **open** while some route joins Suwałki and Kaunas through hexes Russia does not hold, and **cut** otherwise; open at the end, it is worth 10 points. Russia needs a route of Russian-held land from the Kaliningrad oblast to Belarus. Its row counts the turns in a row the road has stood: **5 in a row** wins at once, otherwise it is worth 10 points if it stands at the end.
- **Other goals.** Each row says who holds the place and whether it counts only for your side or for whoever holds it at the end. They are scored when the campaign ends.
- **At the bottom:** what raising the war costs in points, and what it has cost you so far.

Click a goal, or choose it with **↑ / ↓** and press **Enter**: the map moves to its place (both ends for the main goal), and a white ring, joined to the window by a dotted line, marks it while the goal stays chosen.

**Goals on the map** (key **M**, or **Objectives** in the **Map** window; on by default) are amber rings with their names and points. The two ends of your main goal are joined by a dotted line with what to do beside it, such as "Keep this road open, +10", "This road is cut, open it for +10" or "Join Kaliningrad with Belarus, 2 of 5 turns". Click a goal ring to open the Goals window on that row. While the window is open the goals are always shown. See section 12c.

**Journal.** Press **J** (or the **Journal** button at the top left) to read what happened to your side. The window opens at the left; opening it closes the Strikes or Politics tab of the ribbon.

- **Order.** Lines are grouped by turn, newest turn first, under a heading with the date, day or night and the turn number; the current turn is marked **(now)**. The heading stays at the top while you scroll through its lines. Every line of the operation is kept.
- **A line** has a sign for its kind in the side's colour (crosshair for a strike, crossed lines for a battle, arrow for a move, circle for politics), a sentence in your side's words ("We struck the enemy air defence site with Iskander-M ×1: 1 hit, integrity 100 → 55") and the place.
- **What is written:** everything your side did and what the enemy did **to you** (a strike or a battle against you, an enemy halted in contact with your formation). Enemy moves far away are not written. Political lines are bare facts and never say who decided.
- **Filters:** **All**, **Strikes**, **Battles**, **Moves** and **Politics**.
- **Go to the place:** click a line that has a place. The map centres there, and a white ring joined to the window by a dotted line marks it while the line stays chosen.
- **New lines** since you last closed the window have an amber bar on the left until you point at them.

In a strike report, **Enter** (or a click on it) opens the Journal at that strike's line. **J**, **Esc** or **✕** closes the Journal; choosing a formation or opening another window closes it too. A click on the map leaves it open.

### The opponent's leader

The enemy leader is played by the computer. On its turn it gives formation orders, launches strikes and takes political decisions, all under the same rules as you: the same costs, closed countries, incidents and limits. Its turn plays out at once after you press **End turn**; there is nothing to click.
The computer never decides for you whether you fight a battle or have it resolved: for every contact you choose **Fight this battle** or **Resolve now**. In a played battle the enemy companies go for the objectives. Start the game with `--hotseat` to keep both sides human-controlled.

### Contact

A **contact** starts a battle. At the end of a turn, after all orders are carried out, every formation that halted because of contact (see **End of turn**) attacks an enemy formation standing next to it. Arriving next to an enemy at the end of an order does not start a battle. Each formation takes part in at most one battle per turn; a formation left out stays halted, keeps its order and is checked again next turn. Right now every contact leads to a battle (a border rule and fog of war come later).

**Sides and conditions.** The formation that halted is the **attacker**; its mission is *Attack* and its goal is the hex it was heading for. The formation it hit is the **defender**: its mission is *Defend*, unless it was in the March posture, when it is *Caught on the march* (mission *Hold out*). The battle takes place on the terrain of the defender's hex. Each side brings the seven companies of its formation (including its rocket-artillery company) at their current strength, so the battle is 7 against 7, and its posture gives a position bonus for the battle: **Defend +1**, **Attack 0**, **March −1**.

**The name of a battle.** Every battle is named by what is happening – *Assault*, *Assault on the town*, *Forest assault*, *River crossing*, *Defence*, *Defence of the town* or *Contact with the enemy* (a formation caught on the march) – and by the nearest town with the distance and compass direction, e.g. "Contact with the enemy / Suwałki, 5 km east". The attacker and the defender read different names for the same fight. The name appears on the battle screen of the map, in the briefing, the battle HUD, the result and the journal.

**The battlefield.** The battle is fought on the real terrain around the contact point – roads, rivers, lakes and forest – on an area of about 10 × 7.5 km. The defender holds the objective hex in the centre of the map and starts in a cluster around it (within 3 hexes), preferring forest, hills and towns; the attacker enters from the edge of the map facing its approach and must take it by ending its turn on that hex. The battle lasts at most 12 turns from the first contact. If the limit runs out (a draw), the defender holds.

**The battle screen.** When a battle begins the camera centres on the defender's hex, the map is blurred and darkened, and a full screen appears. Only the time line and **Menu** stay over it (**F5** still saves). It shows:

- **The battle's name and place**, for example "Assault on the town: Suwałki, 2 km west". The place is the nearest town or village with the distance and direction from it (the bare name when it is closer than 1.5 km; the hex number when the map has no places).
- **The terrain** and your part: "You attack.", "You defend." or "You are caught on the march."
- **Both forces**, yours on the left: drawings of the unit types, the formation's name, country, whether it attacks or defends, its posture, its strength in per cent and its **fire support**. For your own formation also how many units are left. For the enemy you see which types it has, not how many of each.
- **The odds:** a two-colour bar and the strengths with their ratio, for example "Strength 60 to 66, odds 1 : 1.1" (yours first).
- **The order** behind the attack, "Your order: …" or "Enemy order: …".

**Fire support** is the number of fire-support missions a side has in the coming battle (base 2, lower when its airfields are damaged). A value below the base is marked **reduced** in amber. There is no command-point limit in a battle that starts from the operation. A battle you have resolved uses the same conditions.

**Orders per turn.** Each turn a side may give a limited number of orders (the first order a formation gets in a turn, or one that replaces an order from an earlier turn): 4 with its command posts intact, fewer when they are damaged (by deep strikes), never fewer than 1. Re-aiming an order you gave this turn is free, even at 0 left; cancelling it returns the order. Cancelling an order from an earlier turn refunds nothing, and changing a posture is free. The right end of the ribbon says "n of m can act": how many of your formations can still be given an order this turn (those without one, and no more than the orders you have left). With no orders left, a further order is refused with "No orders left this turn.". The count starts anew at the beginning of your turn.

**Waiting battles.** If several battles start in one turn, the screen says how many wait and lists them under the buttons with their places, marked **Now**, **Next** and **Later** (at most four, then how many more). You settle them one at a time, in that order.

**What you can do.** While a battle waits you cannot give orders or end the turn. The screen has three buttons. They react half a second after the screen appears, so a double click meant for the map answers nothing. While the screen is up, **Tab** and the other map keys do nothing.

- **Fight this battle** (or **B**): you fight it yourself.
- **Resolve now**: the staff settles it for you (below).
- **Look at the map** (or **Esc**): puts the screen aside, so you can look around. A dashed ring marks the place of the battle, and the line "Battle waits: …" under the time line has a **Show** button. Press it, or **B**, to bring the screen back.

Started with `--debug`, the screen also has **Resolve as draw (debug)**, which settles the battle as a draw with every company at its starting strength.

**Resolve now.** The staff settles the battle at once, with no penalty. It uses the same companies at their current strength, the postures (Defend +1, Attack 0, March −1 to the defender's defense), the defender's terrain and the command points. The companies fire in up to 12 rounds with the same dice as in a played battle. A side that has lost nine tenths of its strength breaks, and the other side wins at once; if 12 rounds pass with neither side broken, the defender holds. You can do this only from the battle screen: a battle you started to play cannot be resolved this way.

**Two roles, one player.** On the staff map you are the **leader** – the government and general staff: you give the formations their orders and decide which battles to fight. In a battle you are the **commander** of the companies on the field: you move and fight them to carry out the mission the leader's order gave you, and you cannot change the forces, the terrain, the objectives or anything on the staff map from there. The result of the battle is your report back to the leader.

**Playing the battle.** The 3D battle opens on the real terrain around the contact, with exactly the companies of the two formations at their current strength (the formation's facts on the staff map count the same ones). You command the side you were viewing on the staff map; the enemy is played by the computer. A **briefing** opens first: the formation you command, your **Mission** – the task (Attack, Defend or Hold out) and the objectives in words (take or hold the objective hex, or destroy every enemy company, and the turn the battle ends) – and the **Intent**, the leader's order behind it (for example "Advance to hex 06·01"). Press **Take command, Enter** (or the **Enter** key) to start. The deployment follows. During the battle a line under the time line reminds you of the mission; click it, press **O** or use the **Goals** button (top left) to open the briefing again and re-read the objectives. On the battlefield the goals are marked **Goal 1**, **Goal 2** and so on, and every unit carries its symbol with strength dots (see **Unit symbols** and **Objectives** above).

**How a battle ends.** As any battle: the attacker takes the objective, one side destroys the other, or the turn limit runs out (then the defender holds the field). The result screen (section 8) is your report; press **Back to the map** (or **Enter**).

**Back on the staff map.** After a battle you played, the staff map comes back as you left it – the same camera, selection and view settings. There, and also straight after **Resolve now**, the **battle result** screen appears (see below). Press **Back to the map** (or **Enter** or **Esc**). If another battle waits, its battle screen comes next; otherwise you can end the turn. If you leave a battle from the pause, it is finished automatically from the positions reached and you come back to the same result screen.

**After the battle.** The result is applied to the staff map as soon as the battle is settled. A battle you fought and one you had resolved count exactly the same: only the final state of the companies and who holds the field matter, not how the battle was fought.

- **Losses by company.** Every company keeps the strength it ended the battle with. Strength lost in the battle stays lost on the staff map: the formation is weaker in later battles and its strength total drops. A company reduced to 0 is removed from the formation.
- **Destroyed.** A formation that has no company left is destroyed and disappears from the map.
- **Retreat.** The side that did not hold the field retreats one hex. You see it move once you close the result screen; the next waiting battle comes after that. It goes to a free, passable neighbouring hex, preferring one outside the enemy zones of control and, among those, the one farthest from the enemy. The formation's order is cancelled (reported as "retreated"). If there is no such hex it stays where it is and the report says the retreat is blocked. The winner stays in place and keeps its order. A beaten formation never retreats into a country closed to it.
- **Closed countries.** No battle is fought against a formation standing in a country closed to the attacker; your advance still stops there (contact), but nothing is fought. Battles never raise the escalation level.
- **Readiness.** Every formation has a readiness of 0–100 %, starting at 100 %. Taking part in a battle costs readiness: **15 points for the attacker, 10 for the defender**, whoever wins. At the start of your next turn, a formation that did not fight since your previous turn began regains **10 points** (up to 100 %); a formation that fought does not recover that turn.
- **Readiness and movement.** A formation's move points for a turn under an order are its posture's allowance scaled by its readiness, rounded down and never below 1. Readiness never counts as less than **40 %**, so even an exhausted formation moves at least 40 % of the normal distance. The route preview and the carried-out order use the same figure.

**The battle result screen.** At the top stand **Victory**, **Defeat** or **Draw**, the battle's name and place, and why and when it ended (for example "Objective taken, turn 7"). Below are the two sides, yours on the left, each with:

- drawings of its unit types (in a low window they are smaller and have no words);
- the formation's name and what happened to it: **Holds the field**, **Retreats to** a place, **Retreat blocked** or **Destroyed**;
- a strength bar, "Strength 53 of 60, 7 lost (12 %)", and "Readiness 85 %, was 100 %" (no readiness for a destroyed formation);
- a table of its companies with **Start**, **Left** and **Lost**, and the totals. A company that was destroyed is written in amber.

The battle is over, so the enemy's losses are the true ones. Formations that were not in the battle are not affected.

### Saving

**Saving.** Press **F5**, or **Save** in the **Menu**, on the staff map to save the whole operation: the turn, every formation and its order, the politics, a battle waiting to be fought, and the battles already fought. A "Saved" message confirms it. There is one save slot for the operation "Suwałki Gap": a new save replaces the old one. Saving does not end the turn and you can save as often as you like.

**Continue.** **Continue** at the top of the main menu shows the save; the button on its page loads it and opens the staff map exactly where you left off, viewed from the side you were viewing when you saved. When there is no save yet the entry is greyed out and says "No saved campaign yet". If the save file is damaged, the message "The saved campaign is damaged" appears and nothing is loaded.

**A pending battle.** If a contact battle was waiting when you saved, it is saved too: after Continue the battle screen comes back, so you can fight or resolve it as before.

**Limits.** A battle in progress cannot be saved: **F5** in a campaign battle saves nothing, so finish the battle (or leave it from the pause) first. The view is not saved: the camera position, zoom and tilt, the selection and the display toggles (grid, borders, side colours) start from their defaults after Continue.

Map data: © OpenStreetMap contributors (ODbL); elevation © DLR e.V. / Airbus Defence and Space, provided under Copernicus by the European Union and ESA. Full credits: `data/maps/CREDITS`.

## 12c. Objectives, scoring and the end of an operation

**Starting.** The side window lists **NATO first, then Russia**. The choice decides whose side you see and command; it changes nothing in the operation itself (same map, same forces, same rules; the AI plays the other side). Starting the game with `--side=nato` or `--side=russia` skips the window; an unknown value shows it as usual. A save remembers your side.

**Who holds a hex.** The last side that had a formation on a hex holds it. Points are counted only when the operation ends.

**Points** (from `data/operations/suwalki_gap.tres`):

- Chernyakhovsk airfield 5 for NATO while NATO holds it; Białystok command post 5 and Vilnius 5 for Russia while Russia holds them.
- Grodno depot 10 for whoever holds it at the end.
- The **Suwałki–Kaunas link** (NATO): **connected** at the end – some route of land hexes, none held by Russia, joins Suwałki and Kaunas – = 10 for NATO.
- The **Kaliningrad–Belarus link** (Russia): **connected** at the end – some route of Russian-held land hexes joins the Kaliningrad oblast with Belarus – = 10 for Russia.
- **Escalation**: −3 for each net step of the ladder a side caused (steps it took back count against that).

**Objective changes.** A change of one of **your** objectives – a hex changing holder, your link being cut / restored (NATO: "The Suwałki–Kaunas link is cut" / "… is restored") or established / broken (Russia: "The Kaliningrad–Belarus link is established" / "… is broken"), the connected-round counter advancing or being reset ("Kaliningrad–Belarus link held k/5 rounds", "… broken - counter reset") – shows a **toast** and adds a **journal** entry. Changes of the opponent's own objectives are not reported to you (neutral objectives are reported to both sides). Open the Goals window (**O**) to see the rule and the counter.

**Endings.** A side that has no formations left on the map and none still on their way loses at once, whatever the points are; if both are wiped out at the same moment, it is a draw. Reinforcements that are requested and still to arrive count as still in the game. Otherwise Russia wins at once when its Kaliningrad–Belarus link stays connected for **5 rounds** in a row (the end screen says "Russia held the Kaliningrad–Belarus link long enough"); cutting the Suwałki–Kaunas link alone does not end the game. After **30 rounds** the totals decide: the higher total wins; a difference under **5** is a draw. A nuclear attack ends the operation and nobody wins (a defeat for the side that used it).

**The end screen.** When the operation ends a full screen shows **Victory**, **Defeat** or **Draw** and the reason; a table with your points and the enemy's (a row for each goal that brought points, **Raising the war** and the sum, **Points**); and the number of turns, the battles fought and won, and how many of your brigades were lost.

- **Look at the map** (or **Esc**) puts the screen aside. The map stays readable but no orders can be given. The line "The war is over." with the outcome stays under the time line; its **Show the result** button (or **Enter**) brings the screen back.
- **Main menu** leaves the operation.

Loading a save of an ended operation shows the screen again. A nuclear attack has its own ending without a score (see **Politics** in section 12b).

## 12d. Building and saving a brigade

Choose **Brigades** in the main menu, pick **Poland** or **Russia** and press **Build a brigade**. You take a brigade into battle in a **Skirmish** (section 12e); the campaign does not use your brigades yet.

### The screen

The units of your side are on the left, the brigade's slots in the middle, and the unit under the cursor on the right (drawing, attack, armour, speed, range, units and points per slot). The line on top shows the points you have left; the bar at the bottom counts your units.

A brigade has **12 front line slots** and **6 artillery slots**. Each unit fits only its own row, and one slot holds one platoon or battery of it. You may spend up to **350 points** (250 when the builder is opened from a Skirmish set to 250 points) and field up to **60 units**. You need not use all the slots or points.

| Side | Unit | Row | Units per slot | Points per slot | Attack | Armour | Speed | Range |
|---|---|---|---|---|---|---|---|---|
| Poland | Rosomak (mechanised infantry) | Front line | 6 | 30 | 5 | 2 | 4 | 3 km |
| Poland | Abrams | Front line | 4 | 40 | 7 | 4 | 5 | 3.5 km |
| Poland | K9 Thunder | Artillery | 3 | 21 | 6 | 2 | 3 | 40 km |
| Poland | Homar-K | Artillery | 3 | 18 | 6 | 1 | 3 | 80 km |
| Russia | BTR-82A (motor rifle) | Front line | 6 | 30 | 5 | 2 | 4 | 3 km |
| Russia | T-72B3 | Front line | 3 | 21 | 6 | 4 | 5 | 3 km |
| Russia | Msta-S | Artillery | 3 | 21 | 6 | 2 | 3 | 24.7 km |
| Russia | Uragan | Artillery | 3 | 18 | 6 | 1 | 3 | 35 km |

A mechanised platoon's 6 units are its squads and their carriers; the attack, armour, speed and range shown are the carrier's.

### Filling the slots

| Action | What it does |
|---|---|
| Click a unit in the list, or **Enter** | Adds it to the first free slot of its row |
| Drag from the list to a free slot | Adds it there |
| Drag from the list onto a taken slot | Replaces that unit |
| Drag from slot to slot | Moves it, or swaps the two |
| Drag out of the slots, **✕** on a slot, or **Delete** / Backspace | Removes it |
| **Ctrl+Z** or **Undo** | Takes back a change (up to 50) |
| **Tab** and the arrow keys | Move between units, slots and buttons |
| **Esc** | Cancels a drag, then closes a question or the saved list, then goes back |

A unit dropped on the wrong row goes to the first free slot of its own row.

While you drag, the slots that fit light up blue, the other row is dimmed, the slot you are aiming at turns pale and a label says what letting go will do. The points line shows the total after the drop. **Red** means the drop is refused, with the reason:

- **N points too many**: it would pass 350 points.
- **More than 60 units**: it would pass the unit limit.
- **All 12 (or 6) slots are full**: shown when you click a unit and its row is full. Drag it onto a unit to replace it instead.

A unit that is dimmed in the list, with a red price, can't be added by a click: its row is full or it would break a limit. Replacing another unit with it may still work.

### Starting points

- **Start from** loads a ready-made brigade of your side made for the point limit. For 350 points: Poland has Steel Wall (323 points, 41 units), Town Fighters (330, 51), Long Reach (327, 48), Balanced (340, 49); Russia has Tank Fist (342, 57), Wave (333, 57), Fire Storm (330, 57), Balanced (333, 57). For 250 points they have the same names: Poland Steel Wall (232, 28), Town Fighters (239, 38), Long Reach (239, 35), Balanced (249, 36); Russia Tank Fist (243, 39), Wave (243, 42), Fire Storm (249, 42), Balanced (243, 42).
- **Clear** empties all the slots.

Both can be undone.

### Saving and loading

- **Save** asks for a name (1 to 40 characters) the first time. After that it saves over the same brigade, so changing the name and saving renames it.
- If you already have a brigade with that name, you are asked to **Replace it** or **Cancel**.
- **Open** lists your saved brigades of this side, with their units and points. Click one to load it (Undo brings back what you had). To delete one, press its **✕**, then **Delete** or **Keep**.
- A saved brigade that breaks a rule, for example after a game update changes prices, shows the problem in red in the list. You can still load it: the problems are written under the slots until you fix them. Replacing or removing units is allowed even while it is still over a limit. A file the game can't read is listed as **Can not be read**.

**Back** asks first when your brigade is not saved. The screen needs a window of about 1200 x 700 pixels; on a small window, lower the **HUD size**.

## 12e. Skirmish

A **Skirmish** is a single battle with your own brigade against a brigade of about the same value, played by the computer. Choose **Skirmish** in the main menu.

### The choices

| Choice | Options |
|---|---|
| **You** | Poland or Russia. The enemy is always the other side. |
| **Place** | Szurpiły Lakes, Augustów Forest or Kuźnica crossing: the list on the left, with a picture of the ground |
| **Mission** | Attack, Defend or Meet (below); one sentence beside **Fight** says what you have to do |
| **Points** | 250 or 350: what each brigade may cost |
| **Your brigade** | One of your side's four ready-made brigades for the limit, or one you have saved (see section 12d) |
| **Enemy brigade** | **Any brigade** (one of the other side's ready-made brigades for the limit, picked when the battle starts), a particular ready-made one, or one you have saved for that side |

The map above the choices shows the chosen place with its terrain, roads and rivers, where each side starts (in its colour) and the two goals.

Two cards under the choices show both brigades: name, points, units and what they are made of. **Change** on a card opens the list of brigades for that side:

- The list shows the saved brigades first, then the ready-made ones. Type in **Find by name** to search, show only **Yours** or **Ready-made**, and sort by **Newest** (last saved), **Name** or **Points** (most first). Each row shows the units, points and number of units; one over the limit says by how much, in red.
- **Click** a brigade (or use the arrow keys) to see it large on the right. **Take this brigade**, a **double click** or **Enter** chooses it; **Back** or **Esc** leaves the choice as it was.
- **Edit** opens the brigade builder on the marked brigade and **New brigade** opens it empty, with the Skirmish's point limit. When you come back, the brigade you saved is chosen; if you saved nothing, you are back in the list. In the builder of your own brigade there is also a **Fight** button, which starts the battle with the brigade as it stands; an unsaved one is used for this battle only.
- You can build and choose the enemy's brigade in the same way. **Any brigade** never draws one of yours.
- **Fight** starts the battle. It is greyed out when your brigade or the enemy's may not fight, with the reason beside it: "N points over the limit", "More than 60 units", "The brigade is empty", or "This brigade has units that no longer exist or do not fit". A brigade below the limit may fight.
- Changing **You** chooses your side's Balanced brigade. Changing **Points** keeps a ready-made brigade's name (at the new size). A saved brigade stays chosen even when it is over the new limit. If the chosen enemy brigade is no longer on the list, the enemy goes back to **Any brigade**.
- Your choices, brigade included, are remembered for next time. The first time they are Poland, Szurpiły Lakes, Defend, 350 points, any enemy brigade and Balanced.

### Missions

Every mission has two goals, one north and one south of the middle of the map, about 3 km apart (see **Holding an objective** in section 8), and lasts at most **12 turns**. In every mission, destroying all enemy units wins at once.

| Mission | At the start | Who moves first | How it is decided |
|---|---|---|---|
| **Attack** | The enemy holds both goals and is deployed around them. | You | You win at once if, at the end of your own turn, your units stand in both goals and no enemy unit stands in either. After turn 12 the enemy wins if it still holds both; otherwise it is a draw. |
| **Defend** | You hold both goals and are deployed around them. | The enemy | The enemy wins at once by standing in both goals, with none of your units in them, at the end of its turn. If you still hold both after turn 12, you win; otherwise it is a draw. |
| **Meet** | The goals are nobody's; each side starts at its own end. | You | After turn 12 the side that holds more goals wins (2 to 0 or 1 to 0). An equal number (1 each, or none) is a draw. |

A side that does not start around the goals (the attacker, or both sides in a Meet) starts at its own end of the map: Poland in the west, Russia in the east. A goal stays held after your unit leaves it.

### In the battle

- You first place your units (see Deployment), or press **Place the rest for me**. A briefing, the mission line and the **Goals** button (**O**) work as in a campaign battle.
- There is **no limit of orders** and **no off-map fire support**: your artillery is the artillery of your brigade.
- The units are single vehicles and infantry squads, as bought in the builder.
- The battle **can't be saved**: there is no Save button and F5 does nothing.
- The result screen offers **Fight again** (same choices and brigades, new dice), **Change setup** (back to this page) and **Main menu** (section 8).

### Standing clear and formations

- A unit never stands in water, in a building, against trees or on another unit, and not on a wreck. In a wood it can stand between the trunks; single trees and tree rows need more room.
- You can still drive through trees, past wrecks and over bridges, but a unit cannot end its move on a bridge.
- A move ordered to a spot beside an obstacle ends at the nearest free point close by (within 16 m); if there is none, the move is refused. The marker at the end of the move preview shows where the unit will really stand.
- When you place a unit by hand it is never shifted: a bad place is refused, with the reason ("Water", "Buildings", "Too many trees").
- Platoons are deployed in formations: tanks in a wedge, carriers in a line with their squads behind them, artillery in a column, with the platoons about 200 m apart.
- Some scenery, such as hedges or trees along roads, does not stop a unit.

## 13. Not in the game yet

To avoid confusion – these are **not** part of the current game: taking a brigade you built into the campaign, fog of war (you always see all enemy units), healing or repairing, elevation effects, ammunition, unit experience, vehicles carrying the infantry squads, random maps, choosing a country other than Poland or Russia, victory points, music during battles, and saving a battle to continue later. On real-terrain maps: bridges over lakes and wide rivers (a road across water does not make it passable), houses in villages, and field or forest tracks as roads.
