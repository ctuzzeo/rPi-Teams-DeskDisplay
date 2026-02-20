#!/usr/bin/env python3
import os, sys
sys.path.append(os.path.join(os.path.dirname(__file__), "lib"))
import time
import socket
import requests
import datetime
import argparse
import msal
from dotenv import load_dotenv
from PIL import Image, ImageDraw, ImageFont
from io import BytesIO
from waveshare_epd import epd2in15b

# ─── Configuration ───
load_dotenv()
CLIENT_ID     = os.getenv("CLIENT_ID")
CLIENT_SECRET = os.getenv("CLIENT_SECRET")
TENANT_ID     = os.getenv("TENANT_ID")
DESK_NAME     = os.getenv("DESK_NAME")

AUTHORITY = f"https://login.microsoftonline.com/{TENANT_ID}"
SCOPE     = ["https://graph.microsoft.com/.default"]

# Canvas dims for drawing (landscape) and panel (portrait)
INTER_W, INTER_H = 296, 160
FINAL_W, FINAL_H = 160, 296

# ─── Networking & Auth ───
def wait_for_network(host="8.8.8.8", port=53, timeout=3, retries=10, delay=5):
    for _ in range(retries):
        try:
            s = socket.socket()
            s.settimeout(timeout)
            s.connect((host, port))
            s.close()
            return True
        except socket.error:
            time.sleep(delay)
    return False

def get_access_token():
    app = msal.ConfidentialClientApplication(
        CLIENT_ID, authority=AUTHORITY, client_credential=CLIENT_SECRET
    )
    token = app.acquire_token_for_client(scopes=SCOPE)
    access_token = token.get("access_token")
    if not access_token:
        print(f"Auth error: {token}")
    return access_token

# ─── Desk Mailbox Lookup ───
def get_desk_email(token, desk_name):
    url = (
        "https://graph.microsoft.com/v1.0/users"
        f"?$filter=displayName eq '{desk_name}'"
        "&$select=mail"
    )
    headers = {"Authorization": f"Bearer {token}"}
    print(f"Lookup desk by displayName: '{desk_name}'")
    r = requests.get(url, headers=headers)
    r.raise_for_status()
    items = r.json().get("value", [])
    if not items:
        print(f"No mailbox found for desk '{desk_name}'")
        return None
    email = items[0].get("mail")
    print(f"Found desk mailbox: {email}")
    return email

# ─── Booking Check via calendarView ───
def parse_iso(dt_str):
    if dt_str.endswith("Z"):
        dt_str = dt_str[:-1] + "+00:00"
    return datetime.datetime.fromisoformat(dt_str)

def get_booking_info(token, room_email):
    now = datetime.datetime.utcnow()
    window_start = (now - datetime.timedelta(minutes=1)).isoformat() + "Z"
    window_end   = (now + datetime.timedelta(minutes=1)).isoformat() + "Z"

    url = (
        f"https://graph.microsoft.com/v1.0/users/{room_email}/calendarView"
        f"?startDateTime={window_start}&endDateTime={window_end}"
        "&$select=organizer,start,end,attendees"
    )
    headers = {"Authorization": f"Bearer {token}"}
    print(f"Query calendarView {window_start} -> {window_end}")
    r = requests.get(url, headers=headers)
    r.raise_for_status()
    payload = r.json()
    events = payload.get("value", [])
    print(f"calendarView events returned: {len(events)}")

    for ev in events:
        start = parse_iso(ev["start"]["dateTime"])
        end   = parse_iso(ev["end"]["dateTime"])
        if start <= now <= end:
            organizer = ev["organizer"]["emailAddress"]
            # If the organizer is the room/desk itself, try to pick a human attendee
            if organizer.get("address", "").lower() == str(room_email).lower():
                for attendee in ev.get("attendees", []):
                    # attendee["type"] can be "required", "optional", or "resource"
                    if attendee.get("type") != "resource":
                        organizer = attendee.get("emailAddress", organizer)
                        print(f"Organizer appears to be room; using attendee: {organizer}")
                        break
            else:
                print(f"Active booking found: {organizer}")
            return {"booked": True, "organizer": organizer}
    print("No active booking in window")
    return {"booked": False, "organizer": None}

# ─── Monochrome Photo Download & Conversion ───
def get_user_photo(email, token):
    url = f"https://graph.microsoft.com/v1.0/users/{email}/photo/$value"
    headers = {"Authorization": f"Bearer {token}"}
    print(f"Fetch user photo for: {email}")
    r = requests.get(url, headers=headers)
    if r.status_code == 200:
        return r.content
    else:
        print(f"No photo found for {email} — {r.status_code}")
        return None

def convert_to_monochrome_image(image_data):
    with Image.open(BytesIO(image_data)) as img:
        # Convert to grayscale, resize for panel avatar, then dither to 1-bit
        gray = img.convert("L").resize((80, 80), Image.LANCZOS)
        dithered = gray.convert("1", dither=Image.FLOYDSTEINBERG)
        return dithered

def download_and_save_user_image(email, token):
    image_data = get_user_photo(email, token)
    if not image_data:
        print("Using busy.png as fallback image.")
        return "busy.png"
    image = convert_to_monochrome_image(image_data)
    filename = "user.png"
    image.save(filename, format="PNG")
    print(f"Saved monochrome image: {filename}")
    return filename

# ─── E-Paper Rendering ───
def display_state(epd, name, status, booked, organizer=None):
    black_img = Image.new("1", (INTER_W, INTER_H), 255)
    red_img = Image.new("1", (INTER_W, INTER_H), 255)
    side_margin = 10
    top_margin = 10
    bottom_margin = 10
    image_size = 80
    spacing_between_image_and_text = 10
    divider_thickness = 1

    def load_font(size):
        try:
            return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", size)
        except IOError:
            return ImageFont.load_default()

    status_font = load_font(42)
    draw_black = ImageDraw.Draw(black_img)
    draw_red = ImageDraw.Draw(red_img)

    for desk_font_size in range(24, 12, -1):
        desk_font = load_font(desk_font_size)
        if draw_black.textbbox((0, 0), name, font=desk_font)[2] <= INTER_W - 2 * side_margin:
            break

    name_bbox = draw_black.textbbox((0, 0), name, font=desk_font)
    name_x = (INTER_W - (name_bbox[2] - name_bbox[0])) // 2
    name_y = top_margin
    draw_black.text((name_x, name_y), name, font=desk_font, fill=0)

    name_bottom_y = name_y + (name_bbox[3] - name_bbox[1])
    divider_top_y = name_bottom_y + 4
    draw_black.rectangle([(0, divider_top_y), (INTER_W, divider_top_y + divider_thickness)], fill=0)

    org_font = load_font(20)
    if booked and organizer:
        organizer_name = organizer["name"]
        org_bbox = draw_black.textbbox((0, 0), organizer_name, font=org_font)
        org_x = (INTER_W - (org_bbox[2] - org_bbox[0])) // 2
        org_y = INTER_H - bottom_margin - (org_bbox[3] - org_bbox[1])
        draw_black.text((org_x, org_y), organizer_name, font=org_font, fill=0)
        divider_bottom_y = org_y - 4
    else:
        org_y = INTER_H - bottom_margin - 16
        divider_bottom_y = org_y - 4

    draw_black.rectangle([(0, divider_bottom_y), (INTER_W, divider_bottom_y + divider_thickness)], fill=0)

    mid_top = divider_top_y + divider_thickness + 4
    mid_bottom = divider_bottom_y - 4
    mid_band_height = mid_bottom - mid_top

    img_x = side_margin
    img_y = mid_top + (mid_band_height - image_size) // 2

    if booked and organizer:
        image_file = "user.png" if os.path.exists("user.png") else "busy.png"
    else:
        image_file = "free.png"

    try:
        img = Image.open(image_file).resize((image_size, image_size)).convert("1")
        for y in range(image_size):
            for x in range(image_size):
                if img.getpixel((x, y)) == 0:
                    black_img.putpixel((img_x + x, img_y + y), 0)
    except IOError:
        print(f"Failed to load image {image_file}")

    status_bbox = status_font.getbbox(status)
    status_w = status_bbox[2] - status_bbox[0]
    ascent, descent = status_font.getmetrics()
    status_h = ascent + descent
    status_y = mid_top + (mid_band_height - status_h) // 2
    status_x = img_x + image_size + spacing_between_image_and_text + \
        ((INTER_W - (img_x + image_size + spacing_between_image_and_text)) - status_w) // 2

    if status == "Booked":
        draw_red.text((status_x, status_y), status, font=status_font, fill=0)
    else:
        draw_black.text((status_x, status_y), status, font=status_font, fill=0)

    fb = black_img.rotate(180, expand=False)
    fr = red_img.rotate(180, expand=False)
    print(f"Render to panel: {status} — organizer: {organizer['name'] if organizer else 'N/A'}")
    epd.display(epd.getbuffer(fb), epd.getbuffer(fr))


def diagnose_once():
    if not wait_for_network():
        print("Network down; exiting.")
        return 2

    print("Acquiring token...")
    token = get_access_token()
    if not token:
        print("Auth failed; exiting.")
        return 3

    print(f"DESK_NAME: {DESK_NAME}")
    desk_email = get_desk_email(token, DESK_NAME)
    if not desk_email:
        return 4

    info = get_booking_info(token, desk_email)
    status = "Booked" if info["booked"] else "Free"
    print(f"Computed status: {status}")
    if info["booked"] and info["organizer"]:
        try:
            download_and_save_user_image(info["organizer"]["address"], token)
        except Exception as e:
            print(f"Image download error: {e}")
    else:
        print("No organizer image to fetch.")
    print("Diagnose complete.")
    return 0

# ─── Main Loop ───
def main():
    parser = argparse.ArgumentParser(description="Desk booking monitor")
    parser.add_argument("--diagnose", action="store_true", help="Run one diagnostic cycle and exit")
    args = parser.parse_args()

    if args.diagnose:
        raise SystemExit(diagnose_once())

    if not wait_for_network():
        print("Network down; exiting.")
        return

    print("Initializing e-paper...")
    epd = epd2in15b.EPD()
    epd.init()

    prev = {"booked": None, "organizer": None}
    desk_email = None

    while True:
        # Acquire a fresh token each poll to avoid expiry issues
        token = get_access_token()
        if not token:
            print("Auth failed; retrying after delay...")
            time.sleep(60)
            continue

        if not desk_email:
            desk_email = get_desk_email(token, DESK_NAME)
            if not desk_email:
                time.sleep(60)
                continue

        info = get_booking_info(token, desk_email)
        status = "Booked" if info["booked"] else "Free"
        if info != prev:
            print(f"State change detected -> {status}")
            if info["booked"] and info["organizer"]:
                try:
                    download_and_save_user_image(info["organizer"]["address"], token)
                except Exception as e:
                    print(f"Image download error: {e}")
            else:
                if os.path.exists("user.png"):
                    os.remove("user.png")
                    print("Deleted user.png because the desk is free.")
            display_state(epd, DESK_NAME, status, info["booked"], info["organizer"])
            prev = info
        else:
            print(f"No state change -> still {status}")
        time.sleep(60)

if __name__ == "__main__":
    main()
