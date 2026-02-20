import { expect } from "chai";
import { ethers, network } from "hardhat";

async function moveTime(seconds: number) {
  await network.provider.send("evm_increaseTime", [seconds]);
  await network.provider.send("evm_mine");
}

describe("DAOGovernance - voting and delegation", function () {
  async function fixture() {
    const [admin, alice, bob, carol, recipient] = await ethers.getSigners();
    const Governance = await ethers.getContractFactory("DAOGovernance");
    const gov = await Governance.deploy(5, 400, 1_000_000_000, 3600, ethers.parseEther("2"));
    await gov.waitForDeployment();

    await gov.connect(admin).deposit({ value: ethers.parseEther("100") });
    await gov.connect(alice).deposit({ value: ethers.parseEther("64") });
    await gov.connect(bob).deposit({ value: ethers.parseEther("36") });
    await gov.connect(carol).deposit({ value: ethers.parseEther("25") });

    await gov.connect(admin).propose(1, recipient.address, ethers.parseEther("3"), "delegation proposal");
    await moveTime(10);

    return { gov, admin, alice, bob, carol };
  }

  it("allows one vote per user and stores receipt", async function () {
    const { gov, admin } = await fixture();
    await gov.connect(admin).castVote(1, 1);

    const receipt = await gov.getReceipt(1, admin.address);
    expect(receipt.hasVoted).to.equal(true);
    expect(receipt.support).to.equal(1);

    await expect(gov.connect(admin).castVote(1, 0)).to.be.reverted;
  });

  it("includes delegated voting power when delegate votes", async function () {
    const { gov, alice, bob } = await fixture();

    const powerBefore = await gov.getVotingPower(alice.address);
    await gov.connect(bob).delegate(alice.address);

    const powerAfter = await gov.getVotingPower(alice.address);
    expect(powerAfter).to.be.gt(powerBefore);

    await gov.connect(alice).castVote(1, 1);
    const proposal = await gov.getProposal(1);
    expect(proposal.forVotes).to.equal(powerAfter);

    await expect(gov.connect(bob).castVote(1, 1)).to.be.reverted;
  });

  it("supports undelegation and delegation-loop prevention", async function () {
    const { gov, alice, bob, carol } = await fixture();

    await gov.connect(alice).delegate(bob.address);
    await gov.connect(alice).undelegate();
    expect(await gov.getDelegate(alice.address)).to.equal(ethers.ZeroAddress);

    await gov.connect(alice).delegate(bob.address);
    await gov.connect(bob).delegate(carol.address);
    await expect(gov.connect(carol).delegate(alice.address)).to.be.reverted;
  });

  it("prevents voting outside active window", async function () {
    const { gov, admin } = await fixture();
    await moveTime(500);
    await expect(gov.connect(admin).castVote(1, 1)).to.be.reverted;
  });
});