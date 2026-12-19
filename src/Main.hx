package mods.social_toast_management;

import account.FriendInfo;
import distributedObjects.PlayerGameObject;
import events.ChatLogEvent;
import events.FriendStatusEvent;
import facade.Locale;
import haxe.Json;
import haxe.Timer;
import mods.api.Context;
import mods.api.Mod;
import mods.api.dungeon.Hero;
import mods.api.settings.Choice;
import mods.api.settings.Flag;
import mods.api.settings.Slider;
import openfl.display.DisplayObject;
import openfl.display.DisplayObjectContainer;
import openfl.display.InteractiveObject;
import openfl.display.Sprite;
import openfl.events.DataEvent;
import openfl.events.Event;
import openfl.events.MouseEvent;
import openfl.geom.Point;

/**
 * The friend online/offline and joined/left dungeon toasts, drawn by the mod where the player puts them,
 * at the size chosen, with the hero and the player's picture, the name over the status. The game only
 * tells of friends joining; the mod tells of every player, and each kind can be turned off.
 *
 * The game's own toasts of these kinds are shrunk to nothing (it still plays them, so its queue and chat
 * log lines are unchanged), told apart by the chat log line the game writes right after adding each.
 * Ours sit on the overlay and let every click through, unless they are being moved. Who came or went is
 * read from the game's own events (`eventManager`) and objects, all public: that is why it is `extends`.
 */
class Main extends Mod {
	/**
	 * This mod's contract with other mods (Popup Hider), kept as is in later versions. On the game's
	 * `eventManager`, another mod sends HIDE_EVENT as an `openfl.events.DataEvent` whose `data` lists the
	 * kinds of toast not to show, comma-separated: `friends` (online/offline), `joins` (joined/left); ""
	 * for none. This mod sends READY_EVENT (a plain Event) when it starts, so a mod that started first
	 * can send its list again.
	 */
	public static inline final HIDE_EVENT = "social_toast_management:hide";

	public static inline final READY_EVENT = "social_toast_management:ready";

	/** The dungeon screens' layer, where the game adds its toasts. */
	static inline var SCREENS_LAYER = 50;

	/** Toasts waiting their turn at most; the oldest goes first if more come. */
	static inline var MAX_WAITING = 8;

	/** A short pause between two toasts, so the next reads as new. */
	static inline var GAP_MS = 300;

	static inline var SPACING = 6;

	static inline var MARGIN = 12;

	/** Players found before your hero is on the floor, or this soon after, were already there: no "joined". */
	static inline var START_GRACE = 1.0;

	/** The game makes a player's object before it knows the name: the name is read this much later. */
	static inline var NAME_MS = 1000;

	/** A player gone this long without a floor change has left; on a floor change everyone is remade. */
	static inline var LEAVE_MS = 1500;

	/** The chat log types the game writes for the toasts this mod replaces. */
	static final REPLACED = ["FRIEND_STATUS_ONLINE", "FRIEND_STATUS_OFFLINE", "JOINED_DUNGEON", "LEFT_DUNGEON"];

	var ctx:Context;

	var hideOnline:Flag;

	var hideJoins:Choice;

	var move:Flag;

	var size:Slider;

	var fade:Slider;

	var seconds:Slider;

	var showHero:Flag;

	var screens:Null<DisplayObject>;

	/** Our toasts, top to bottom, on the overlay; each holds its own picture views until it goes. */
	var stack:Sprite;

	var shown:Array<Toast> = [];

	var waiting:Array<Void->Void> = [];

	/** The sample shown while the toasts are being moved. */
	var sample:Null<Toast>;

	/** The stack's saved top-left corner; null for the game's place, at the right. */
	var saved:Null<{x:Float, y:Float}>;

	var dragOffset:Null<Point>;

	/** A toast the game just added: its chat log line, written next, says which kind it is. */
	var added:Null<DisplayObject>;

	/** The game's toasts shrunk, held while on screen only, to give back on dispose. */
	var shrunk:Array<{clip:DisplayObject, scaleX:Float, scaleY:Float}> = [];

	/** Players met in this run, by id: kept from floor to floor, so no one "joins" on each floor. */
	var players:Map<Int, Player> = new Map();

	/** Changes with each floor start, floor end and town: a leave waiting across one was not a leave. */
	var epoch:Int = 0;

	var floorStart:Float = 0;

	var timers:Array<Timer> = [];

	var onChatLogListener:Event->Void;

	var onFriendListener:Event->Void;

	var onDungeonListener:Event->Void;

	var onHideListener:Event->Void;

	/** The kinds another mod asked not to show (HIDE_EVENT). */
	var hiddenKinds:String = "";

	override public function init(ctx:Context):Void {
		this.ctx = ctx;
		hideOnline = ctx.settings.flag("hideOnline", "Hide online/offline", "Friend is now online/offline toasts.", false);
		hideJoins = ctx.settings.choice("hideJoins", "Hide joined/left", "Joined/left dungeon toasts to hide.", [
			{value: "none", label: "None"},
			{value: "both", label: "Both"},
			{value: "friends", label: "Friends only"},
			{value: "others", label: "Randoms only"}
		], "none");
		move = ctx.settings.flag("move", "Move toasts", "Drag the sample toast. Off to lock.", false);
		// 0 to 99: the MODS page cuts a third digit. 0 = tiny, 40 = as made, 99 = about double (see zoom).
		size = ctx.settings.slider("size", "Toast size", "40 = normal, 0 = tiny, 99 = about double.", 0, 99, 1, 40);
		fade = ctx.settings.slider("fade", "Transparency", "In percent: 0 = solid.", 0, 99, 1, 0);
		// 5 s, as long as the game's own toasts.
		seconds = ctx.settings.slider("seconds", "Toast time", "Seconds on screen. 0 = no toasts.", 0, 10, 1, 5);
		fade.onChange(function(value) stack.alpha = 1 - value / 100);
		showHero = ctx.settings.flag("hero", "Show hero", "The hero's picture before the player's.", true);
		hideOnline.onChange(function(on) ctx.log("hide online/offline: " + on));
		hideJoins.onChange(function(value) ctx.log("hide joined/left: " + value));
		showHero.onChange(function(on) {
			ctx.log("show hero: " + on);
			showSample();
		});
		// Not logged: the slider calls this at every step while dragged. Each toast logs its size instead.
		size.onChange(function(value) {
			stack.scaleX = stack.scaleY = zoom(value);
			place();
		});
		move.onChange(function(on) {
			ctx.log("move toasts: " + on);
			if (!on && dragOffset != null)
				stopDrag(null);
			showSample();
		});

		saved = loadPosition();
		stack = new Sprite();
		stack.mouseChildren = false;
		stack.mouseEnabled = false;
		stack.scaleX = stack.scaleY = zoom(size.value);
		stack.alpha = 1 - fade.value / 100;
		ctx.overlay.addChild(stack);
		stack.addEventListener(MouseEvent.MOUSE_DOWN, startDrag);

		ctx.onFloorEnter(function(_) epoch++);
		// The game itself tells of friends joining only once your hero is on the floor: the same start here.
		// Cleared on leaving a floor, not on entering one, so the order of the two events does not matter.
		ctx.onHeroSpawned(function(hero:Hero) {
			if (hero.local && floorStart == 0)
				floorStart = Timer.stamp();
		});
		ctx.onFloorExit(function(_) {
			epoch++;
			floorStart = 0;
		});
		ctx.onTownEnter(function() {
			epoch++;
			floorStart = 0;
			players = new Map();
		});
	}

	override public function ready(ctx:Context):Void {
		var game = ctx.core.facade;
		screens = game.sceneGraphManager.getLayer(SCREENS_LAYER);
		if (screens != null)
			screens.addEventListener(Event.ADDED, onAdded);
		onChatLogListener = onChatLog;
		onFriendListener = onFriendStatus;
		onDungeonListener = onDungeonStatus;
		game.eventManager.addEventListener("CHAT_LOG_EVENT", onChatLogListener);
		game.eventManager.addEventListener("FRIEND_STATUS_EVENT", onFriendListener);
		game.eventManager.addEventListener("FRIEND_DUNGEON_STATUS_EVENT", onDungeonListener);
		onHideListener = function(event:Event) {
			var asked = Std.downcast(event, DataEvent);
			var kinds = asked == null || asked.data == null ? "" : asked.data;
			if (kinds == hiddenKinds)
				return;
			hiddenKinds = kinds;
			ctx.log("toasts hidden by another mod: " + (kinds == "" ? "none" : kinds));
		};
		game.eventManager.addEventListener(HIDE_EVENT, onHideListener);
		game.eventManager.dispatchEvent(new Event(READY_EVENT));
		showSample();
	}

	override public function dispose():Void {
		var game = ctx.core.facade;
		if (game != null && onChatLogListener != null) {
			game.eventManager.removeEventListener("CHAT_LOG_EVENT", onChatLogListener);
			game.eventManager.removeEventListener("FRIEND_STATUS_EVENT", onFriendListener);
			game.eventManager.removeEventListener("FRIEND_DUNGEON_STATUS_EVENT", onDungeonListener);
			game.eventManager.removeEventListener(HIDE_EVENT, onHideListener);
		}
		hiddenKinds = "";
		if (screens != null)
			screens.removeEventListener(Event.ADDED, onAdded);
		for (timer in timers)
			timer.stop();
		timers = [];
		if (dragOffset != null)
			stopDrag(null);
		for (toast in shown)
			toast.destroy();
		shown = [];
		waiting = [];
		if (sample != null)
			sample.destroy();
		sample = null;
		for (entry in shrunk)
			if (entry.clip.stage != null && entry.clip.scaleX == 0) {
				entry.clip.scaleX = entry.scaleX;
				entry.clip.scaleY = entry.scaleY;
			}
		shrunk = [];
		players = new Map();
		added = null;
		stack.removeEventListener(MouseEvent.MOUSE_DOWN, startDrag);
		if (stack.parent != null)
			stack.parent.removeChild(stack);
		screens = null;
	}

	// --- The game's own toasts -------------------------------------------------------------------

	/** The game's toast box: a label and an icon, added to the layer itself. */
	function onAdded(event:Event):Void {
		var clip:DisplayObject = cast event.target;
		var box = Std.downcast(clip, DisplayObjectContainer);
		if (clip.parent == screens && box != null && box.getChildByName("label") != null && box.getChildByName("icon") != null)
			added = clip;
	}

	/** The game logs each toast right after adding it: the kinds this mod draws itself are shrunk away. */
	function onChatLog(event:Event):Void {
		var log = Std.downcast(event, ChatLogEvent);
		var clip = added;
		added = null;
		if (log == null || clip == null || clip.stage == null || REPLACED.indexOf(log.chatLogType) < 0)
			return;
		shrunk = [for (entry in shrunk) if (entry.clip.stage != null) entry];
		shrunk.push({clip: clip, scaleX: clip.scaleX, scaleY: clip.scaleY});
		// Scale, not alpha: another mod (Popup Hider) may set its alpha, and this must not undo that.
		clip.scaleX = clip.scaleY = 0;
		var interactive = Std.downcast(clip, InteractiveObject);
		if (interactive != null)
			interactive.mouseEnabled = false;
	}

	// --- Who came and went -----------------------------------------------------------------------

	/** A friend logged in or out: the game skips one who is in your dungeon, and so does the mod. */
	function onFriendStatus(event:Event):Void {
		var status = Std.downcast(event, FriendStatusEvent);
		if (status == null || hideOnline.value || hiddenBy("friends"))
			return;
		var game = ctx.core.facade;
		if (Std.isOfType(game.gameObjectManager.getReferenceFromId(status.friendId), PlayerGameObject))
			return;
		var found:Dynamic = game.dbAccountInfo.friendInfos.itemFor(status.friendId);
		if (!Std.isOfType(found, FriendInfo))
			return;
		var friend:FriendInfo = cast found;
		var key = status.status ? "NEWS_FEED_FRIEND_ONLINE" : "NEWS_FEED_FRIEND_OFFLINE";
		show(friend.name, friend.skinId, friend.steamAvatarUrl, words(key), status.status ? Toast.GOOD : Toast.GONE, null);
	}

	/** A player's object came into the dungeon or went: each floor remakes them all, so that is sorted out. */
	function onDungeonStatus(event:Event):Void {
		var status = Std.downcast(event, FriendStatusEvent);
		if (status == null)
			return;
		var game = ctx.core.facade;
		var id:Int = status.friendId;
		if (game.dbAccountInfo != null && id == (game.dbAccountInfo.id : Int))
			return;
		if (status.status)
			joined(id);
		else
			left(id, read(id));
	}

	function joined(id:Int):Void {
		if (players.exists(id))
			return;
		players.set(id, null);
		var quiet = ctx.state.floor == null || floorStart == 0 || Timer.stamp() - floorStart < START_GRACE;
		later(NAME_MS, function() {
			var player = read(id);
			if (player == null)
				return;
			players.set(id, player);			if (!quiet && wanted(player))
				show(player.name, player.skin, player.steamUrl, words("NEWS_FEED_PLAYER_JOINED_DUNGEON"), Toast.GOOD, player.friend);
		});
	}

	/** Only while a floor is on: at a dungeon's end the game lets every player go on the way to town. */
	function left(id:Int, now:Null<Player>):Void {
		if (ctx.state.floor == null)
			return;
		var since = epoch;
		later(LEAVE_MS, function() {
			if (since != epoch || ctx.state.floor == null)
				return;
			var player = now != null ? now : players.get(id);
			players.remove(id);
			if (player != null && player.name != "" && wanted(player))
				show(player.name, player.skin, player.steamUrl, words("NEWS_FEED_PLAYER_LEFT_DUNGEON"), Toast.GONE, player.friend);
		});
	}

	/** What the game knows of a player in the dungeon, or null once the object is gone. */
	function read(id:Int):Null<Player> {
		var object = Std.downcast(ctx.core.facade.gameObjectManager.getReferenceFromId(id), PlayerGameObject);
		if (object == null)
			return players.get(id);
		var look = object.heroPreloadLook;
		var player = new Player(object.screenName == null ? "" : object.screenName, look == null ? 0 : (look.skinType : Int),
			object.steamAvatarUrl, object.isFriend);
		return player.name == "" ? players.get(id) : player;
	}

	function wanted(player:Player):Bool {
		if (hiddenBy("joins"))
			return false;
		return switch (hideJoins.value) {
			case "both": false;
			case "friends": !player.friend;
			case "others": player.friend;
			default: true;
		}
	}

	function hiddenBy(kind:String):Bool {
		return hiddenKinds.split(",").indexOf(kind) >= 0;
	}

	// Toast size slider to scale: 0 -> 0.2, 40 -> 1 (as made), 99 -> 2.18.
	static function zoom(value:Float):Float {
		return (value + 10) / 50;
	}

	static function tag(friend:Null<Bool>):String {
		return friend == null ? null : friend ? "FRIEND" : "RANDOM";
	}

	/** The game's own words, without the space it puts before them, in capitals as its chat log has them. */
	function words(key:String):String {
		var text = StringTools.trim(Locale.getString(key));
		return text.toUpperCase();
	}

	function later(ms:Int, run:Void->Void):Void {
		var timer:Timer = null;
		timer = Timer.delay(function() {
			timers.remove(timer);
			run();
		}, ms);
		timers.push(timer);
	}

	// --- Our toasts ------------------------------------------------------------------------------

	/** friend: null for online/offline (always a friend), else whether the player in your dungeon is one. */
	function show(name:String, skin:Int, steamUrl:String, status:String, color:Int, friend:Null<Bool>):Void {
		if (seconds.value <= 0)
			return;
		// One at a time, like the game: the others wait in line, built only when their turn comes.
		if (shown.length > 0) {
			waiting.push(function() show(name, skin, steamUrl, status, color, friend));
			if (waiting.length > MAX_WAITING)
				waiting.shift();
			return;
		}
		var toast = new Toast(ctx.core.facade, name, skin, steamUrl, status, color, tag(friend), showHero.value, false);
		shown.push(toast);
		ctx.log("toast: " + name + (friend == null ? "" : " (" + tag(friend).toLowerCase() + ")") + " " + status.toLowerCase() + " (size " + size.value + ", transparency " + fade.value + " %, " + seconds.value + " s)");
		layOut();
		later(Std.int(seconds.value * 1000), function() {
			if (shown.remove(toast)) {
				toast.destroy();
				layOut();
				if (waiting.length > 0)
					later(GAP_MS, showNext);
			}
		});
	}

	function showNext():Void {
		if (shown.length > 0 || waiting.length == 0)
			return;
		var next = waiting.shift();
		next();
	}

	/** The sample to drag while moving is on; nothing otherwise. */
	function showSample():Void {
		if (sample != null)
			sample.destroy();
		sample = null;
		var game = ctx.core.facade;
		if (move.value && game != null) {
			var me = game.dbAccountInfo;
			var name = me != null && me.name != null && me.name != "" ? me.name : "PLAYER";
			// Your own hero; 151 is the game's default portrait.
			var skin:Int = me != null && me.activeAvatarInfo != null && me.activeAvatarInfo.skinId > 0 ? me.activeAvatarInfo.skinId : 151;
			// Your own Steam picture too, so the sample shows both pictures.
			sample = new Toast(game, name, skin, game.mSteamAvatarUrl, words("NEWS_FEED_PLAYER_JOINED_DUNGEON"), Toast.GOOD, tag(true), showHero.value, true);
		}
		stack.mouseEnabled = move.value;
		stack.buttonMode = move.value;
		layOut();
	}

	/** Top to bottom from the saved corner: the sample first while moving. */
	function layOut():Void {
		var y:Float = 0;
		var all:Array<Toast> = sample == null ? shown.copy() : [sample].concat(shown);
		for (toast in all) {
			if (toast.parent != stack)
				stack.addChild(toast);
			toast.x = 0;
			toast.y = y;
			y += Toast.HEIGHT + SPACING;
		}
		// The stack's own grab area while moving: its toasts let the mouse through, so they cannot be held.
		var g = stack.graphics;
		g.clear();
		if (sample != null) {
			g.beginFill(0x000000, 0);
			g.drawRect(0, 0, sample.width, Toast.HEIGHT);
			g.endFill();
		}
		place();
	}

	function place():Void {
		if (dragOffset != null)
			return;
		var scale = stack.scaleX;
		var w = stack.numChildren == 0 ? 0 : stack.width;
		var x = saved == null ? ctx.viewWidth - w - MARGIN : saved.x;
		var y = saved == null ? 150 : saved.y;
		stack.x = clamp(x, 0, ctx.viewWidth - w);
		stack.y = clamp(y, 0, ctx.viewHeight - Toast.HEIGHT * scale);
	}

	function startDrag(e:MouseEvent):Void {
		if (!move.value || stack.stage == null)
			return;
		e.stopPropagation();
		var at = ctx.overlay.globalToLocal(new Point(e.stageX, e.stageY));
		dragOffset = new Point(at.x - stack.x, at.y - stack.y);
		stack.stage.addEventListener(MouseEvent.MOUSE_MOVE, drag);
		stack.stage.addEventListener(MouseEvent.MOUSE_UP, stopDrag);
	}

	function drag(e:MouseEvent):Void {
		if (dragOffset == null)
			return;
		var at = ctx.overlay.globalToLocal(new Point(e.stageX, e.stageY));
		stack.x = clamp(at.x - dragOffset.x, 0, ctx.viewWidth - stack.width);
		stack.y = clamp(at.y - dragOffset.y, 0, ctx.viewHeight - Toast.HEIGHT * stack.scaleY);
	}

	function stopDrag(e:MouseEvent):Void {
		if (stack.stage != null) {
			stack.stage.removeEventListener(MouseEvent.MOUSE_MOVE, drag);
			stack.stage.removeEventListener(MouseEvent.MOUSE_UP, stopDrag);
		}
		if (dragOffset == null)
			return;
		dragOffset = null;
		// A click without a move changes nothing: no write.
		if (saved != null && Math.round(saved.x) == Math.round(stack.x) && Math.round(saved.y) == Math.round(stack.y))
			return;
		saved = {x: stack.x, y: stack.y};
		savePosition();
		ctx.log("toasts moved to " + Math.round(stack.x) + ", " + Math.round(stack.y));
	}

	static function clamp(value:Float, low:Float, high:Float):Float {
		return high < low ? low : Math.max(low, Math.min(high, value));
	}

	function positionFile():String {
		return ctx.data + "/position.json";
	}

	function loadPosition():Null<{x:Float, y:Float}> {
		try {
			if (!sys.FileSystem.exists(positionFile()))
				return null;
			var read:Dynamic = Json.parse(sys.io.File.getContent(positionFile()));
			var x = Std.parseFloat(Std.string(read.x));
			var y = Std.parseFloat(Std.string(read.y));
			return Math.isNaN(x) || Math.isNaN(y) ? null : {x: x, y: y};
		} catch (e:Dynamic) {
			ctx.log("position.json unreadable, using the default place: " + e);
			return null;
		}
	}

	function savePosition():Void {
		try {
			if (saved != null)
				sys.io.File.saveContent(positionFile(), Json.stringify({x: Math.round(saved.x), y: Math.round(saved.y)}));
		} catch (e:Dynamic) {
			ctx.log("could not save the position: " + e);
		}
	}
}

/** What the toasts need of a player. */
class Player {
	public var name:String;

	public var skin:Int;

	public var steamUrl:String;

	public var friend:Bool;

	public function new(name:String, skin:Int, steamUrl:String, friend:Bool) {
		this.name = name;
		this.skin = skin;
		this.steamUrl = steamUrl;
		this.friend = friend;
	}
}
