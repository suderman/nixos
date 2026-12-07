{
  uid = 1000;
  description = "Jon Suderman";
  # June reaches her workers in my accounts from bot.
  openssh.authorizedUsers = ["jon" "june"];
  extraGroups = ["wheel"]; # sudo
}
