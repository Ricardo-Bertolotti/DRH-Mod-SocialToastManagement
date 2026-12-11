package mods.social_toast_management;

import facade.DBFacade;
import openfl.display.Sprite;
import openfl.filters.GlowFilter;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;
import uI.portrait.PlayerPortraitView;

/**
 * One toast, drawn at 100 % (the stack scales them all): the hero's picture (an option), the player's
 * Steam picture, then the name over the status on a line of its own. The pictures are the game's own
 * portrait views, which draw the hero from the game's files and the Steam picture the game already uses
 * for that player.
 */
class Toast extends Sprite {
	public static inline var HEIGHT = 64;

	static inline var PAD = 8;

	static inline var PICTURE = 48;

	static inline var GAP = 6;

	static inline var TEXT_GAP = 10;

	/** A long name is shrunk to this width, so the toast stays a toast. */
	static inline var NAME_W = 240;

	public static inline var GOOD = 0x7CFC5A;

	public static inline var GONE = 0xFF5A4A;

	static inline var FRIEND = 0x6EC8FF;

	static inline var RANDOM = 0xB4B4B4;

	var pictures:Array<PlayerPortraitView> = [];

	public function new(game:DBFacade, name:String, skin:Int, steamUrl:String, status:String, color:Int, tag:Null<String>, showHero:Bool, framed:Bool) {
		super();
		mouseEnabled = false;
		mouseChildren = false;
		var x:Float = PAD;
		var hasSteam = steamUrl != null && steamUrl != "";
		// The hero, then the player's picture; with neither shown, the hero stands for the player.
		if (showHero || !hasSteam)
			x = picture(game, skin, null, x);
		if (hasSteam)
			x = picture(game, skin, steamUrl, x);
		x += TEXT_GAP - GAP;
		var nameField = text(name, 19, 0xFFCC00, x, PAD + 2);
		if (nameField.width > NAME_W)
			nameField.scaleX = nameField.scaleY = NAME_W / nameField.width;
		var nameEnd = x + nameField.width;
		// FRIEND or RANDOM after the name, for joined/left: who it is at a glance.
		if (tag != null) {
			var tagField = text(tag, 12, tag == "FRIEND" ? FRIEND : RANDOM, nameEnd + 8, PAD + 7);
			nameEnd = tagField.x + tagField.width;
		}
		var statusField = text(status, 15, color, x, PAD + 28);
		var w = Math.max(nameEnd, x + statusField.width) + PAD + 4;
		var g = graphics;
		g.lineStyle(framed ? 3 : 2, 0xFFCC00, framed ? 1 : 0.9);
		g.beginFill(0x2A1A0C, 0.92);
		g.drawRoundRect(0, 0, w, HEIGHT, 14, 14);
		g.endFill();
	}

	function picture(game:DBFacade, skin:Int, steamUrl:Null<String>, x:Float):Float {
		var view = new PlayerPortraitView(game, PICTURE, true);
		view.update(skin, steamUrl);
		view.x = x;
		view.y = PAD;
		addChild(view);
		pictures.push(view);
		return x + PICTURE + GAP;
	}

	function text(words:String, size:Int, color:Int, x:Float, y:Float):TextField {
		var field = new TextField();
		field.selectable = false;
		field.mouseEnabled = false;
		field.autoSize = TextFieldAutoSize.LEFT;
		field.defaultTextFormat = new TextFormat("_sans", size, color, true);
		field.text = words;
		field.filters = [new GlowFilter(0x000000, 1, 3, 3, 4)];
		field.x = x;
		field.y = y;
		addChild(field);
		return field;
	}

	/** Lets the pictures go (they stop loading) and leaves the screen. */
	public function destroy():Void {
		for (view in pictures)
			view.destroy();
		pictures = [];
		if (parent != null)
			parent.removeChild(this);
	}
}
