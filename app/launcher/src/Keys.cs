// PUBLIC half of the update-signing key (private key: /opt/cali-premium-bot/data/update-signing-key.pem on the VPS).
// Only files signed with that private key are installed by the launcher.
namespace CaliTweaks.Launcher
{
    static class Keys
    {
        public const string UpdatePublicKey = "<RSAKeyValue><Modulus>rFj9T/8MagrfiqQZkVZyLBm8F2S/CoV1XufiJi9IxAT/2f10C/0Q1VzjgfnDBgLR36yxnexxXXtYBaVqBVSqlhO8bq9vWgK78eVbiP9EFrtjSJKGo6zg0mX1jFqBIqJ429rarWemW8Gjmd517ismAzgUm+rFfcwCrZXriumO30od3hzm4NmxLNV/MhWbrGvBpZJySD4XikMsuGeoLRg0O3wnm7xvINyxM6omyaJ91gwruX2ixqnb/StOWxpJYk31uNLVXkapoO7mWXKUwVp/ceZI94vkoQ0L7USsKkHMCGVrn+xdCxnhFDwK1M74dGSERlJKo/slnmNqzlk2W0FUrATZMfK5zO0hhuTIQj1nhskU/ycUcDQXMR/VA7vidQwd8t1xvXOOGUJwTY9JBV38rmW/Bp08otEFRV+9WTJTMwbegaiOgdM0R7zJnjISR6cX/suqi+z++p4Edjn3b4gNihBlFL3BRq6zLVDVfYiV+Mc8KUGCEQvrcxK37LhMoBMx</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>";
    }
}
