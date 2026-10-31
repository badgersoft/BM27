class_name BadgerLogo
extends RefCounted
## The Badger-soft logo: a white paw on a navy disc (assets/images).

const PATH := "res://assets/images/badgersoft_logo.png"


static func texture() -> Texture2D:
	return load(PATH) as Texture2D
