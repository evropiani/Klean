import Foundation

/// Translates the labels of Apple's on-device image classifier (the Vision
/// framework's `VNClassifyImageRequest`) into Klean's albums.
///
/// The classifier knows a fixed list of 1,303 labels. Every label that says
/// something about which album a picture belongs in is listed here by hand;
/// the rest (furniture, tools, clothing and so on) are deliberately left out,
/// because they describe what happens to be in a picture rather than what the
/// picture is of. A label the table does not know simply has no effect.
enum LabelMap {
    /// The album a label points to, or nil when it says nothing useful.
    static func category(for identifier: String) -> AlbumCategory? {
        table[identifier.lowercased()]
    }

    /// Labels for pictures that were drawn, designed or captured from a
    /// screen rather than photographed, which is weak evidence of a meme.
    static func isGraphic(_ identifier: String) -> Bool {
        graphicLabels.contains(identifier.lowercased())
    }

    /// The classifier's own label for something that looks like a capture of
    /// a screen. iOS only flags screenshots taken on this device, so this is
    /// how screenshots received from other people are recognised.
    static let screenshotLabel = "screenshot"

    static let graphicLabels: Set<String> = ["illustrations", "screenshot", "diagram", "chart"]

    /// Every label with its album, for tests and diagnostics.
    static var allMappings: [String: AlbumCategory] { table }

    private static let table: [String: AlbumCategory] = {
        var table: [String: AlbumCategory] = [:]
        for (category, labels) in vocabulary {
            for label in labels.split(whereSeparator: \.isWhitespace) {
                table[String(label)] = category
            }
        }
        return table
    }()

    private static let vocabulary: [(AlbumCategory, String)] = [
        (.people, """
            adult baby child crowd people teen
            """),
        (.pets, """
            adult_cat alligator_crocodile angelfish animal ant aquarium arachnid arthropods australian_shepherd
            barracuda basenji basset beagle bear bee bernese_mountain bichon bird bison boar bobcat bulldog
            butterfly camel canine cat caterpillar centipede cephalopod cetacean chameleon cheetah chihuahua
            chinchilla clownfish cockatoo collie corgi cougar cow coyote_wolf crab dachshund dalmatian deer
            doberman dog dolphin donkey dove dragonfly eagle elephant elk feline ferret fish fishbowl fishtank
            flamingo fox frog gastropod gecko gerbil german_shepherd giraffe goat goldfish greyhound gull guppy
            hamster hedgehog heron hippopotamus horse hound hummingbird husky hyena iguana insect
            irish_wolfhound jack_russell_terrier jellyfish kangaroo kitten koala koi ladybug lemur leopard lion
            lionfish lizard llama lynx malamute malinois mammal marsupial mastiff millipede mollusk
            monitor_lizard moose moth newfoundland ostrich otter owl panda parakeet parrot peacock pelican
            penguin peregrine pig pigeon pitbull pomeranian poodle porcupine poultry prairie_dog puffer_fish
            puffin pug python rabbit raccoon raptor rat rattlesnake raven reptile retriever rhinoceros
            ridgeback rodent rottweiler saint_bernard sandpiper scarab schnauzer scorpion seahorse seal sealion
            setter shark sheep sheepdog skunk snail snake snake_other spaniel sparrow spider squirrel starfish
            stingray stork sunfish swan swordfish terrier tiger toad tortoise toucan trout turtle ungulates
            urchin vizsla vulture walrus weimaraner whale woodpecker worm zebra zoo
            """),
        (.food, """
            almond anchovy antipasti apple apricot artichoke arugula asparagus avocado bacon bagel baked_goods
            baklava banana bar bean beef beer beet bell_pepper berry biryani biscotti biscuit blackberry
            blueberry bread broccoli brownie bruschetta bubble_tea burrito butter cake cake_regular cakestand
            candy candy_cane candy_other cantaloupe caprese caramel carrot cashew casserole cauliflower celery
            cereal cheese cheesecake cherry chestnut chives chocolate chocolate_chip chopsticks cilantro
            citrus_fruit clam cocktail coconut coffee coffee_bean coleslaw condiment cookie corn cranberry
            crepe croissant cucumber cupcake curry daikon dessert dill donut drink dumpling durian edamame egg
            eggplant falafel fig flan fondue food fried_chicken fried_egg fries frozen_dessert fruit fruitcake
            garlic gingerbread grape grapefruit green_beans grill grilled_chicken guacamole guava gyoza
            habanero ham hamburger herb honey honeydew hotdog hummus ice_cream jalapeno jello jelly juice kebab
            kiwi kohlrabi leek lemon lemongrass lettuce lime liquor lobster lollipop lychee macadamia mackerel
            mandarine mango mangosteen margarita marshmallow martini matzo meat meatball melon milkshake mojito
            muffin mussel mustard naan nachos nectarine nut oatmeal omelet onion oranges oyster paella pancake
            papaya passionfruit pasta pastry pea peach peanut pear pecan pepper_veggie pepperoni persimmon
            pickle pie pierogi pineapple pistachio pita pizza plum pomegranate popcorn popsicle potato pretzel
            pudding pumpkin quesadilla quinoa radish rambutan ramen raspberry red_wine restaurant rhubarb rice
            risotto roe rosemary rotisserie salad salami salmon samosa sandwich sangria sardine satay
            sauerkraut sausage scallop scone scrambled_eggs seabass seafood seasonings sesame shawarma
            shellfish shellfish_prepared smoothie snapper soda souffle soup souvlaki spaghetti spareribs
            sparkling_wine spice spinach springroll starfruit steak stir_fry strawberry strudel sugar_cube
            sunflower_seeds sushi tabbouleh taco taffy tapas tapioca_pearls taro tea_drink tempura tequila
            teriyaki tiramisu tomato tortilla tuna turmeric vegetable waffle wasabi watermelon white_bread
            white_wine wine wine_bottle wonton yogurt yolk zucchini
            """),
        (.nature, """
            aurora beach begonia blizzard blossom blue_sky bonsai bouquet branch cactus camping canyon
            carnation cave celestial_body celestial_body_other chrysanthemum cliff cloudy clover coral_reef
            cornflower creek daffodil dahlia daisy dandelion decorative_plant desert dirt_road eucalyptus_tree
            evergreen farm ferns flower flower_arrangement foliage forest garden geyser glacier grass
            greenhouse hiking hill holly ice iceberg island ivy jungle lake lava lightning lily mangrove
            maple_tree marigold moon moss mountain mushroom nest night_sky oak_tree ocean orchard orchid
            palm_tree park path petunia plant poinsettia rainbow rice_field river rocks rose sand sand_dune
            sandcastle seashell sequoia shore shrub sky snapdragon snow spiderweb storm sun sunflower
            sunset_sunrise tent thunderstorm tornado trail tree tulip underwater vegetation vineyard volcano
            water water_body waterfall waterways wetland wheat willow
            """),
        (.city, """
            airport alley apartment arch barn belltower bridge building castle cityscape clock_tower crosswalk
            dome domicile fountain gargoyle graffiti harbour house_single lighthouse megalith monument museum
            obelisk pier pyramid ruins sidewalk skyscraper stained_glass statue storefront street street_sign
            tower traffic_light train_station windmill
            """),
        (.vehicles, """
            aircraft airplane ambulance atv automobile backhoe barge bicycle boat bulldozer bus car convertible
            cruise_ship dashboard engine_vehicle firetruck forklift formula_one_car helicopter houseboat jeep
            limousine monorail motorcycle motorhome police_car rickshaw rowboat sailboat scooter semi_truck
            snowmobile speedboat sportscar streetcar submarine_water suv tachometer tractor train train_real
            tramway truck van vehicle warship watercraft yacht
            """),
        (.sports, """
            archery arena athletics badminton ball ballgames barbell baseball baseball_bat basketball
            billiards bleachers bodyboard bowling boxing breakdancing bungee canoe cheerleading cricket_sport
            cycling diving dressage dumbbell equestrian fencing_sport fishing football frisbee go_kart golf
            golf_ball golf_club golf_course grand_prix gymnastics hangglider health_club hockey hurdle
            ice_skates ice_skating jetski jockey_horse kayak kickboxing kiteboarding martial_arts medal
            motocross motorsport nascar paintball parachute parasailing ping_pong polo puck putt racquet
            rafting rink rock_climbing rodeo rollerskates rollerskating rugby scoreboard scuba skateboard
            skateboarding skatepark skating ski_boot ski_equipment skiing skydiving sled sledding snorkeling
            snowboard snowboarding snowshoe soccer softball sport sports_equipment squash_sport stadium sumo
            surfboard surfing swimming tennis trampoline treadmill trophy volleyball wakeboarding waterpolo
            watersport wetsuit windsurfing winter_sport workout wrestling yoga
            """),
        (.events, """
            airshow amusement_park auditorium ballet ballet_dancer balloon bellydance birthday_cake bride
            bridesmaid bullfighting carnival carousel celebration ceremony christmas_decoration christmas_tree
            circus clown concert conference costume dancing deejay disco_ball dragon_parade easter_egg
            entertainer fairground ferris_wheel firecracker fireworks gift graduation groom hula
            jack_o_lantern juggling karaoke nightclub orchestra parade performance pyrotechnics rollercoaster
            samba santa_claus singer sparkler theater wedding wedding_cake wedding_dress
            """),
        (.documents, """
            book calendar chalkboard chart checkbook coupon credit_card diagram document envelope flipchart
            handwriting magazine map newspaper passport printed_page receipt sticky_note ticket whiteboard
            """),
    ]
}
