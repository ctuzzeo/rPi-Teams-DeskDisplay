#!/bin/bash
# First-time setup script for Raspberry Pi Desk Display
# This script automates the entire setup process and only asks for the desk name

set -e

# Ensure we're using bash, not sh
if [ -z "$BASH_VERSION" ]; then
    exec /bin/bash "$0" "$@"
fi

# ============================================================================
# STATIC CONFIGURATION - Update these values as needed
# ============================================================================
# Azure AD Configuration
CLIENT_ID=""
CLIENT_SECRET=""
TENANT_ID=""
FUNCTION_URL="https://desk-display-function-ct.azurewebsites.net"

# GitHub Configuration
GITHUB_USERNAME=""
GITHUB_TOKEN=""
GIT_REPO_URL="https://${GITHUB_USERNAME}:${GITHUB_TOKEN}@github.com/ctuzzeo/DeskDisplay.git"
PROJECT_DIR="$HOME/desk_display"
# ============================================================================

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Print colored output
print_info() {
    echo -e "${CYAN}ℹ️  $1${NC}"
}

print_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

print_error() {
    echo -e "${RED}❌ $1${NC}"
}

print_header() {
    echo ""
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}$1${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo ""
}

# Check if running on Raspberry Pi (optional check)
if [ ! -f /proc/device-tree/model ] || ! grep -q "Raspberry Pi" /proc/device-tree/model 2>/dev/null; then
    print_warning "This script is designed for Raspberry Pi. Continuing anyway..."
fi

print_header "Desk Display - First Time Setup"

# ============================================================================
# Step 1: Get Desk Name
# ============================================================================
print_info "Step 1: Desk Configuration"
echo ""
read -p "Enter the desk name for this Raspberry Pi (e.g., 'Peterborough Desk 01'): " DESK_NAME

if [ -z "$DESK_NAME" ]; then
    print_error "Desk name cannot be empty!"
    exit 1
fi

print_success "Desk name set to: $DESK_NAME"
echo ""

# ============================================================================
# Step 2: Check Prerequisites
# ============================================================================
print_info "Step 2: Checking Prerequisites"

# Check for Python 3 (try multiple methods)
PYTHON3_CMD=""
if command -v python3 &> /dev/null; then
    PYTHON3_CMD="python3"
elif [ -f /usr/bin/python3 ]; then
    PYTHON3_CMD="/usr/bin/python3"
elif [ -f /usr/local/bin/python3 ]; then
    PYTHON3_CMD="/usr/local/bin/python3"
else
    print_error "Python 3 is not installed. Please install it first."
    print_info "Install with: sudo apt-get install python3"
    exit 1
fi

PYTHON_VERSION=$($PYTHON3_CMD --version 2>&1)
print_success "Found $PYTHON_VERSION at $PYTHON3_CMD"

# Check for pip
if ! command -v pip3 &> /dev/null; then
    print_warning "pip3 not found. Installing..."
    sudo apt-get update
    sudo apt-get install -y python3-pip
fi
print_success "pip3 is available"

# Check for git
if ! command -v git &> /dev/null; then
    print_warning "git not found. Installing..."
    sudo apt-get update
    sudo apt-get install -y git
fi
print_success "git is available"

# Check for virtualenv
if ! $PYTHON3_CMD -m venv --help &> /dev/null; then
    print_warning "venv module not found. Installing python3-venv..."
    sudo apt-get update
    sudo apt-get install -y python3-venv
fi
print_success "venv module is available"

echo ""

# ============================================================================
# Step 3: Clone or Update Repository
# ============================================================================
print_info "Step 3: Setting up Repository"

if [ -d "$PROJECT_DIR" ] && [ -d "$PROJECT_DIR/.git" ]; then
    print_warning "Repository already exists at $PROJECT_DIR"
    read -p "Update existing repository? (y/n): " UPDATE_REPO
    if [ "$UPDATE_REPO" = "y" ] || [ "$UPDATE_REPO" = "Y" ]; then
        cd "$PROJECT_DIR"
        print_info "Pulling latest changes..."
        git pull origin main || print_warning "Failed to pull. Continuing with existing code..."
        print_success "Repository updated"
    else
        print_info "Using existing repository"
    fi
else
    print_info "Cloning repository to $PROJECT_DIR..."
    git clone "$GIT_REPO_URL" "$PROJECT_DIR"
    print_success "Repository cloned"
fi

cd "$PROJECT_DIR"
print_success "Working directory: $PROJECT_DIR"
echo ""

# ============================================================================
# Step 4: Create Virtual Environment
# ============================================================================
print_info "Step 4: Setting up Python Virtual Environment"

if [ -d "venv" ]; then
    print_warning "Virtual environment already exists"
    read -p "Recreate virtual environment? (y/n): " RECREATE_VENV
    if [ "$RECREATE_VENV" = "y" ] || [ "$RECREATE_VENV" = "Y" ]; then
        print_info "Removing existing virtual environment..."
        rm -rf venv
        $PYTHON3_CMD -m venv venv
        print_success "Virtual environment recreated"
    else
        print_info "Using existing virtual environment"
    fi
else
    $PYTHON3_CMD -m venv venv
    print_success "Virtual environment created"
fi

# Activate virtual environment
source venv/bin/activate
print_success "Virtual environment activated"
echo ""

# ============================================================================
# Step 5: Install Python Dependencies
# ============================================================================
print_info "Step 5: Installing Python Dependencies"

# Install hardware-specific libraries first (via apt for better compatibility)
print_info "Installing hardware-specific libraries (RPi.GPIO, spidev, gpiozero)..."
if command -v apt-get &> /dev/null; then
    sudo apt-get update -qq
    if sudo apt-get install -y python3-rpi.gpio python3-spidev python3-gpiozero 2>/dev/null; then
        print_success "Hardware libraries installed via apt"
    else
        print_warning "apt packages not available, installing via pip in venv..."
        pip install RPi.GPIO spidev gpiozero
        print_success "Hardware libraries installed via pip"
    fi
else
    print_warning "apt-get not available, installing via pip..."
    pip install RPi.GPIO spidev gpiozero
    print_success "Hardware libraries installed via pip"
fi

# Also ensure all hardware libraries are available in the virtual environment
print_info "Verifying hardware libraries in virtual environment..."
if ! python3 -c "import spidev" 2>/dev/null; then
    print_info "Installing spidev in virtual environment..."
    pip install spidev
fi
if ! python3 -c "import RPi.GPIO" 2>/dev/null; then
    print_info "Installing RPi.GPIO in virtual environment..."
    pip install RPi.GPIO
fi
if ! python3 -c "import gpiozero" 2>/dev/null; then
    print_info "Installing gpiozero in virtual environment..."
    pip install gpiozero
fi
print_success "All hardware libraries verified"

if [ -f "requirements.txt" ]; then
    print_info "Installing packages from requirements.txt..."
    pip install --upgrade pip --quiet
    pip install -r requirements.txt
    print_success "Python dependencies installed"
else
    print_warning "requirements.txt not found. Installing basic dependencies..."
    pip install --upgrade pip --quiet
    pip install requests msal python-dotenv Pillow
    print_success "Basic dependencies installed"
fi
echo ""

# ============================================================================
# Step 6: Verify/Install Waveshare E-Paper Library
# ============================================================================
print_info "Step 6: Verifying Waveshare E-Paper Library"

# Check if waveshare_epd files are already in lib/ (from git)
if [ -d "lib/waveshare_epd" ] && [ -f "lib/waveshare_epd/epd2in15b.py" ]; then
    print_success "Waveshare e-Paper library files found in lib/waveshare_epd/"
    print_info "Files are already available from git repository"
else
    # Automatically install if files are missing (no prompt)
    print_warning "Waveshare e-Paper library files not found in lib/waveshare_epd/"
    print_info "Downloading and installing Waveshare e-Paper library..."
    
    EPD_DIR="$HOME/e-Paper"
    
    if [ -d "$EPD_DIR" ]; then
        print_info "Removing existing e-Paper directory..."
        rm -rf "$EPD_DIR"
    fi
    
    print_info "Cloning Waveshare e-Paper repository to ~/e-Paper..."
    git clone https://github.com/waveshare/e-Paper.git "$EPD_DIR"
    
    # Try to find the Python library directory
    VENV_PYTHON="$PROJECT_DIR/venv/bin/python3"
    
    # Create lib directory structure
    mkdir -p "$PROJECT_DIR/lib/waveshare_epd"
    
    if [ -d "$EPD_DIR/RaspberryPi_JetsonNano/python" ]; then
        cd "$EPD_DIR/RaspberryPi_JetsonNano/python"
        print_info "Installing waveshare_epd library into virtual environment..."
        "$VENV_PYTHON" setup.py install
        
        # Copy only the specific files we need to lib/ folder
        print_info "Copying required waveshare_epd files to lib/ folder..."
        if [ -d "waveshare_epd" ]; then
            cp waveshare_epd/__init__.py "$PROJECT_DIR/lib/waveshare_epd/" 2>/dev/null || true
            cp waveshare_epd/epd2in15b.py "$PROJECT_DIR/lib/waveshare_epd/" 2>/dev/null || true
            cp waveshare_epd/epdconfig.py "$PROJECT_DIR/lib/waveshare_epd/" 2>/dev/null || true
            print_success "Required Waveshare files copied to lib/waveshare_epd/"
        else
            print_warning "waveshare_epd directory not found after installation"
        fi
    elif [ -d "$EPD_DIR/RaspberryPi/python" ]; then
        cd "$EPD_DIR/RaspberryPi/python"
        print_info "Installing waveshare_epd library into virtual environment..."
        "$VENV_PYTHON" setup.py install
        
        # Copy only the specific files we need to lib/ folder
        print_info "Copying required waveshare_epd files to lib/ folder..."
        if [ -d "waveshare_epd" ]; then
            cp waveshare_epd/__init__.py "$PROJECT_DIR/lib/waveshare_epd/" 2>/dev/null || true
            cp waveshare_epd/epd2in15b.py "$PROJECT_DIR/lib/waveshare_epd/" 2>/dev/null || true
            cp waveshare_epd/epdconfig.py "$PROJECT_DIR/lib/waveshare_epd/" 2>/dev/null || true
            print_success "Required Waveshare files copied to lib/waveshare_epd/"
        else
            print_warning "waveshare_epd directory not found after installation"
        fi
    else
        print_warning "Could not find e-Paper Python library directory"
        print_info "You may need to install it manually. Check the Waveshare documentation."
    fi
    
    cd "$PROJECT_DIR"
    # Clean up the downloaded repository
    rm -rf "$EPD_DIR"
    print_success "Waveshare e-Paper library installation complete"
fi
echo ""

# ============================================================================
# Step 7: Create .env File
# ============================================================================
print_info "Step 7: Creating Environment Configuration"

if [ -f ".env" ]; then
    print_warning ".env file already exists"
    read -p "Overwrite existing .env file? (y/n): " OVERWRITE_ENV
    if [ "$OVERWRITE_ENV" != "y" ] && [ "$OVERWRITE_ENV" != "Y" ]; then
        print_info "Keeping existing .env file"
        echo ""
        # Still show what should be in it
        print_info "Current .env file contents:"
        cat .env
        echo ""
    else
        CREATE_ENV=true
    fi
else
    CREATE_ENV=true
fi

if [ "$CREATE_ENV" = true ]; then
    print_info "Creating .env file..."
    cat > .env << EOF
# Azure AD Configuration
CLIENT_ID=$CLIENT_ID
CLIENT_SECRET=$CLIENT_SECRET
TENANT_ID=$TENANT_ID

# Desk Configuration
DESK_NAME=$DESK_NAME

# Azure Function Configuration
FUNCTION_URL=$FUNCTION_URL
EOF
    print_success ".env file created"
    print_info "Environment variables configured:"
    echo "  - CLIENT_ID: $CLIENT_ID"
    echo "  - CLIENT_SECRET: [hidden]"
    echo "  - TENANT_ID: $TENANT_ID"
    echo "  - DESK_NAME: $DESK_NAME"
    echo "  - FUNCTION_URL: $FUNCTION_URL"
fi
echo ""

# ============================================================================
# Step 8: Install Systemd Service (Optional)
# ============================================================================
print_info "Step 8: Systemd Service Installation"

    read -p "Install as a systemd service (runs on boot)? (y/n): " INSTALL_SERVICE
if [ "$INSTALL_SERVICE" = "y" ] || [ "$INSTALL_SERVICE" = "Y" ]; then
    # Add user to gpio group for GPIO access (automated)
    print_info "Configuring GPIO permissions..."
    CURRENT_USER=${SUDO_USER:-$USER}
    if [ "$CURRENT_USER" = "root" ]; then
        CURRENT_USER="pi"
    fi
    print_info "Adding user '$CURRENT_USER' to gpio group for hardware access..."
    sudo usermod -a -G gpio "$CURRENT_USER" 2>/dev/null && print_success "User added to gpio group" || print_warning "Could not add user to gpio group"
    print_warning "⚠️  You will need to log out and back in (or reboot) for GPIO permissions to take effect"
    
    if [ "$EUID" -ne 0 ]; then
        print_warning "Service installation requires sudo. Running with sudo..."
        sudo bash -c "
            cp '$PROJECT_DIR/desk-display.service' /etc/systemd/system/desk-display.service
            systemctl daemon-reload
            systemctl enable desk-display.service
        "
    else
        cp "$PROJECT_DIR/desk-display.service" /etc/systemd/system/desk-display.service
        systemctl daemon-reload
        systemctl enable desk-display.service
    fi
    
    print_success "Systemd service installed and enabled"
    echo ""
    print_info "Service commands:"
    echo "  - Start:   sudo systemctl start desk-display.service"
    echo "  - Stop:    sudo systemctl stop desk-display.service"
    echo "  - Status:  sudo systemctl status desk-display.service"
    echo "  - Logs:    sudo journalctl -u desk-display.service -f"
    echo ""
    
    read -p "Start the service now? (y/n): " START_SERVICE
    if [ "$START_SERVICE" = "y" ] || [ "$START_SERVICE" = "Y" ]; then
        if [ "$EUID" -ne 0 ]; then
            sudo systemctl start desk-display.service
        else
            systemctl start desk-display.service
        fi
        sleep 2
        if [ "$EUID" -ne 0 ]; then
            sudo systemctl status desk-display.service --no-pager -l
        else
            systemctl status desk-display.service --no-pager -l
        fi
    fi
else
    print_info "Skipping systemd service installation"
    print_info "You can run the application manually with:"
    echo "  cd $PROJECT_DIR"
    echo "  source venv/bin/activate"
    echo "  python3 main.py"
fi
echo ""

# ============================================================================
# Step 9: Test Setup (Optional)
# ============================================================================
print_info "Step 9: Testing Setup"

read -p "Run a quick test? (y/n): " RUN_TEST
if [ "$RUN_TEST" = "y" ] || [ "$RUN_TEST" = "Y" ]; then
    print_info "Testing Python imports..."
    python3 -c "
import sys
try:
    import requests
    import msal
    from dotenv import load_dotenv
    from PIL import Image
    print('✅ All required packages imported successfully')
except ImportError as e:
    print(f'❌ Import error: {e}')
    sys.exit(1)
" && print_success "Import test passed" || print_error "Import test failed"
    
    print_info "Checking .env file..."
    if [ -f ".env" ]; then
        source .env
        if [ -n "$CLIENT_ID" ] && [ -n "$TENANT_ID" ] && [ -n "$DESK_NAME" ]; then
            print_success ".env file looks good"
        else
            print_warning ".env file may be missing some values"
        fi
    else
        print_error ".env file not found"
    fi
else
    print_info "Skipping test"
fi
echo ""

# ============================================================================
# Summary
# ============================================================================
print_header "Setup Complete! 🎉"

print_success "Desk Display has been set up successfully!"
echo ""
print_info "Summary:"
echo "  📁 Project directory: $PROJECT_DIR"
echo "  🖥️  Desk name: $DESK_NAME"
echo "  🐍 Python virtual environment: $PROJECT_DIR/venv"
echo "  ⚙️  Configuration file: $PROJECT_DIR/.env"
if [ "$INSTALL_SERVICE" = "y" ] || [ "$INSTALL_SERVICE" = "Y" ]; then
    echo "  🔧 Systemd service: Installed and enabled"
fi
echo ""
print_info "Next steps:"
echo "  1. Verify your .env file has the correct credentials"
echo "  2. Test the display: cd $PROJECT_DIR && source venv/bin/activate && python3 main.py"
if [ "$INSTALL_SERVICE" != "y" ] && [ "$INSTALL_SERVICE" != "Y" ]; then
    echo "  3. Install service later: sudo ./install-service.sh"
fi
echo "  4. View logs: sudo journalctl -u desk-display.service -f"
echo ""
print_warning "Remember to update the static credentials at the top of this script if they change!"
echo ""

